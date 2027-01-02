#include "drivemanager.hpp"
#include "driveutils.hpp"
#include "fileutils.hpp"

#include <QAbstractEventDispatcher>
#include <QCoreApplication>
#include <QDir>
#include <QFile>
#include <QFutureWatcher>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QList>
#include <QProcess>
#include <QSettings>
#include <QStorageInfo>
#include <QThread>
#include <QtConcurrent>

#pragma push_macro("signals")
#undef signals
#include <glib.h>
#include <gio/gio.h>
#pragma pop_macro("signals")

#include <algorithm>
#include <utility>

namespace wormhole::core {

using namespace driveutils;

namespace {

// Removable mounted media first, then internal mounted drives, then unmounted media.
int driveSortKey(const DriveItem& drive) {
    if (drive.isRemovable && drive.isMounted) return 0;
    if (drive.isMounted) return 1;
    if (drive.isRemovable) return 2;
    return 3;
}

struct RefreshResult {
    bool ok = false;
    QVector<DriveItem> drives;
};

RefreshResult collectDrives() {
    QProcess proc;
    proc.start(QStringLiteral("lsblk"), {
        QStringLiteral("-J"), QStringLiteral("-o"),
        QStringLiteral("NAME,TRAN,LABEL,MOUNTPOINTS,SIZE,TYPE,FSTYPE,RM,HOTPLUG,MODEL,PARTTYPE"),
    });
    if (!proc.waitForStarted(1500)) return {};
    if (!proc.waitForFinished(3000)) {
        proc.kill();
        proc.waitForFinished(500);
        return {};
    }
    if (proc.exitStatus() != QProcess::NormalExit || proc.exitCode() != 0) return {};

    const QByteArray out = proc.readAllStandardOutput();
    const QJsonDocument doc = QJsonDocument::fromJson(out);
    if (!doc.isObject()) return {};

    QVector<DriveItem> foundDrives;
    const QJsonArray blockdevices = doc.object()["blockdevices"].toArray();

    auto parseDevice = [&](auto self, const QJsonObject& obj, const QString& parentModel,
                           const QString& parentTransport, bool parentRemovable) -> void {
        const QString name = obj["name"].toString();
        const QString type = obj["type"].toString();
        const QString fstype = obj["fstype"].toString();
        const QString label = obj["label"].toString();
        const QString size = obj["size"].toString();
        const QString partType = obj["parttype"].toString();
        QString model = obj["model"].toString();
        if (model.isEmpty()) model = parentModel;

        // HOTPLUG is also set on some fixed SATA disks, so only treat it as removable
        // when it is attached over USB. Partition children often omit TRAN and inherit
        // it from their parent disk.
        QString transport = obj["tran"].toString().trimmed().toLower();
        if (transport.isEmpty()) transport = parentTransport;
        const bool usbHotplug = obj["hotplug"].toBool() && transport == QLatin1String("usb");
        const bool rm = obj["rm"].toBool() || usbHotplug || parentRemovable;

        QString mountPoint;
        if (obj["mountpoints"].isArray()) {
            const QJsonArray mps = obj["mountpoints"].toArray();
            // Prefer the root or removable-media mount when a filesystem is bind-mounted
            // in several places (e.g. btrfs subvolumes), so the name stays meaningful.
            auto pickMount = [&](const QString& preferred, bool exact) {
                for (const auto& mpVal : mps) {
                    const QString mp = mpVal.toString();
                    if (mp.isEmpty() || mp == QLatin1String("[SWAP]")) continue;
                    if (exact ? mp == preferred : isAtOrUnder(mp, preferred)) {
                        mountPoint = mp;
                        return true;
                    }
                }
                return false;
            };
            if (!pickMount(QStringLiteral("/"), true) &&
                !pickMount(QStringLiteral("/run/media"), false) &&
                !pickMount(QStringLiteral("/home"), false) &&
                !pickMount(QStringLiteral("/mnt"), false)) {
                for (const auto& mpVal : mps) {
                    const QString mp = mpVal.toString();
                    if (!mp.isEmpty() && mp != QLatin1String("[SWAP]")) {
                        mountPoint = mp;
                        break;
                    }
                }
            }
        } else {
            mountPoint = obj["mountpoint"].toString();
            if (mountPoint == QLatin1String("[SWAP]")) mountPoint.clear();
        }

        const QString devPath = QLatin1String("/dev/") + name;

        // Filter out swap and unmounted loop devices
        const bool isLoopUnmounted = (type == QLatin1String("loop") && mountPoint.isEmpty());
        const bool isSwap = (fstype == QLatin1String("swap"));
        const bool isValidFs = !fstype.isEmpty() && !isSwap && !isLoopUnmounted;

        if ((type == QLatin1String("part") || type == QLatin1String("disk") ||
             (type == QLatin1String("loop") && !mountPoint.isEmpty())) && isValidFs) {
            qint64 freeBytes = 0;
            qint64 totalBytes = 0;
            if (!mountPoint.isEmpty()) {
                const QStorageInfo storage(mountPoint);
                if (storage.isValid() && storage.isReady()) {
                    freeBytes = storage.bytesFree();
                    totalBytes = storage.bytesTotal();
                }
            }

            foundDrives.append({
                displayNameFor(label, mountPoint, model, name),
                devPath,
                mountPoint,
                size,
                fstype,
                model.trimmed(),
                !mountPoint.isEmpty(),
                rm,
                isSystemPartition(label, mountPoint, fstype, partType, parseLsblkSize(size), rm),
                freeBytes,
                totalBytes
            });
        }

        if (obj["children"].isArray()) {
            const QJsonArray children = obj["children"].toArray();
            for (const auto& child : children) {
                self(self, child.toObject(), model, transport, rm);
            }
        }
    };

    for (const auto& dev : blockdevices) {
        parseDevice(parseDevice, dev.toObject(), QString(), QString(), false);
    }

    return { true, foundDrives };
}

struct CommandResult {
    bool ok = false;
    QString out;
    QString err;
};

CommandResult runCommand(const QString& program, const QStringList& args, int timeoutMs) {
    QProcess proc;
    proc.start(program, args);
    if (!proc.waitForStarted(1500)) {
        return { false, {}, QStringLiteral("Failed to start %1").arg(program) };
    }
    if (!proc.waitForFinished(timeoutMs)) {
        proc.kill();
        proc.waitForFinished(500);
        return { false, {}, QStringLiteral("%1 timed out").arg(program) };
    }
    CommandResult result;
    result.out = QString::fromUtf8(proc.readAllStandardOutput()).trimmed();
    result.err = QString::fromUtf8(proc.readAllStandardError()).trimmed();
    result.ok = proc.exitStatus() == QProcess::NormalExit && proc.exitCode() == 0;
    return result;
}

QString cleanError(QString message) {
    message = message.trimmed();
    if (message.startsWith(QLatin1String("Error: ")))
        message.remove(0, 7);
    return message;
}

QString findMountPointViaLsblk(const QString& devicePath) {
    const CommandResult result = runCommand(
        QStringLiteral("lsblk"), { QStringLiteral("-no"), QStringLiteral("MOUNTPOINTS"), devicePath }, 2000);
    if (!result.ok) return {};
    for (const QString& line : result.out.split(QLatin1Char('\n'))) {
        const QString trimmed = line.trimmed();
        if (!trimmed.isEmpty() && trimmed != QLatin1String("[SWAP]"))
            return trimmed;
    }
    return {};
}

struct MountOutcome {
    bool ok = false;
    QString mountPoint;
    QString error;
};

MountOutcome mountDeviceBlocking(const QString& devicePath) {
    const CommandResult result = runCommand(
        QStringLiteral("udisksctl"), { QStringLiteral("mount"), QStringLiteral("-b"), devicePath }, 10000);

    // lsblk uses machine-readable output and reflects the actual mount table, so prefer
    // it over parsing human-readable udisksctl text.
    QString mountPoint = findMountPointViaLsblk(devicePath);
    if (mountPoint.isEmpty())
        mountPoint = mountPointFromUdisksOutputs(result.out, result.err);

    if (!mountPoint.isEmpty() && QDir(mountPoint).exists())
        return { true, mountPoint, {} };

    QString error = result.err;
    if (error.isEmpty()) error = result.out;
    if (error.isEmpty()) error = QStringLiteral("Failed to mount %1").arg(devicePath);
    return { false, {}, cleanError(error) };
}

struct OperationOutcome {
    bool ok = false;
    QString error;
};

OperationOutcome unmountDeviceBlocking(const QString& devicePath) {
    const CommandResult result = runCommand(
        QStringLiteral("udisksctl"), { QStringLiteral("unmount"), QStringLiteral("-b"), devicePath }, 5000);
    if (result.ok) return { true, {} };

    QString error = result.err;
    if (error.isEmpty()) error = result.out;
    if (error.isEmpty()) error = QStringLiteral("Failed to unmount %1").arg(devicePath);
    return { false, cleanError(error) };
}

OperationOutcome ejectDeviceBlocking(const QString& devicePath) {
    const CommandResult unmount = runCommand(
        QStringLiteral("udisksctl"), { QStringLiteral("unmount"), QStringLiteral("-b"), devicePath }, 5000);
    const CommandResult powerOff = runCommand(
        QStringLiteral("udisksctl"), { QStringLiteral("power-off"), QStringLiteral("-b"), devicePath }, 5000);
    if (powerOff.ok) return { true, {} };

    const CommandResult eject = runCommand(QStringLiteral("eject"), { devicePath }, 5000);
    if (eject.ok) return { true, {} };

    QString error = powerOff.err;
    if (error.isEmpty()) error = eject.err;
    if (error.isEmpty()) error = unmount.err;
    if (error.isEmpty()) error = QStringLiteral("Failed to safely remove %1").arg(devicePath);
    return { false, cleanError(error) };
}

template <typename T, typename Handler>
void runAsync(QObject* context, QFuture<T> future, Handler handler) {
    auto* watcher = new QFutureWatcher<T>(context);
    QObject::connect(watcher, &QFutureWatcher<T>::finished, context,
                     [watcher, handler = std::move(handler)]() {
                         const T result = watcher->result();
                         watcher->deleteLater();
                         handler(result);
                     });
    watcher->setFuture(std::move(future));
}

} // namespace

DriveManager* DriveManager::instance() {
    static auto* inst = new DriveManager(qApp);
    return inst;
}

DriveManager::DriveManager(QObject* parent)
    : QAbstractListModel(parent) {
    loadSettings();

    m_refreshDebounce.setSingleShot(true);
    m_refreshDebounce.setInterval(150);
    connect(&m_refreshDebounce, &QTimer::timeout, this, &DriveManager::refresh);

    // Safety net for mounts that do not emit GIO/UDisks notifications (e.g. manual mount).
    // Timers only run while at least one Sidebar is observing the model.
    m_pollTimer.setInterval(10000);
    connect(&m_pollTimer, &QTimer::timeout, this, &DriveManager::refresh);

    if (QFile::exists("/proc/mounts")) {
        m_mountWatcher.addPath("/proc/mounts");
        connect(&m_mountWatcher, &QFileSystemWatcher::fileChanged, this, &DriveManager::scheduleRefresh);
    }

    m_volumeMonitor = g_volume_monitor_get();
    if (m_volumeMonitor) {
        const char* signalNames[] = {
            "mount-added", "mount-removed",
            "volume-added", "volume-removed",
            "drive-connected", "drive-disconnected",
        };
        for (const char* signalName : signalNames) {
            g_signal_connect(m_volumeMonitor, signalName, G_CALLBACK(&DriveManager::onVolumeMonitorEvent), this);
        }

        // When Qt is not using its GLib event dispatcher, GIO volume signals sit in the
        // default GLib main context and are never delivered unless we pump it ourselves.
        const auto* dispatcher = QAbstractEventDispatcher::instance();
        const bool glibDispatcher = dispatcher &&
            QString::fromLatin1(dispatcher->metaObject()->className()).contains(QLatin1String("Glib"));
        if (!glibDispatcher) {
            m_useGlibPump = true;
            m_glibPumpTimer.setInterval(200);
            connect(&m_glibPumpTimer, &QTimer::timeout, this, []() {
                if (g_main_context_pending(nullptr))
                    g_main_context_iteration(nullptr, FALSE);
            });
        }
    }
}

DriveManager::~DriveManager() {
    if (m_volumeMonitor) {
        g_signal_handlers_disconnect_by_data(m_volumeMonitor, this);
        g_object_unref(m_volumeMonitor);
        m_volumeMonitor = nullptr;
    }
}

void DriveManager::onVolumeMonitorEvent(void*, void*, void* userData) {
    auto* self = static_cast<DriveManager*>(userData);
    if (QThread::currentThread() == self->thread()) {
        self->scheduleRefresh();
    } else {
        QMetaObject::invokeMethod(self, [self]() { self->scheduleRefresh(); }, Qt::QueuedConnection);
    }
}

void DriveManager::scheduleRefresh() {
    if (m_activeCount == 0) return;
    m_refreshDebounce.start();
}

int DriveManager::rowCount(const QModelIndex& parent) const {
    if (parent.isValid()) return 0;
    return static_cast<int>(m_drives.size());
}

QVariant DriveManager::data(const QModelIndex& index, int role) const {
    if (!index.isValid() || index.row() < 0 || index.row() >= m_drives.size())
        return {};

    const auto& d = m_drives.at(index.row());
    switch (role) {
    case NameRole: return d.name;
    case DevicePathRole: return d.devicePath;
    case MountPointRole: return d.mountPoint;
    case SizeFormattedRole: return d.sizeFormatted;
    case FsTypeRole: return d.fsType;
    case ModelRole: return d.model;
    case IsMountedRole: return d.isMounted;
    case IsRemovableRole: return d.isRemovable;
    case IsSystemRole: return d.isSystem;
    case BytesFreeRole: return d.bytesFree;
    case BytesTotalRole: return d.bytesTotal;
    case FreeSpaceFormattedRole: {
        if (d.bytesTotal > 0) {
            return QString("%1 free of %2").arg(FileUtils::formatSize(d.bytesFree), FileUtils::formatSize(d.bytesTotal));
        }
        return d.sizeFormatted;
    }
    case IsHiddenRole: return isDeviceHidden(d.devicePath, d.name, d.isSystem);
    case Qt::DisplayRole: return d.name;
    default: return {};
    }
}

QHash<int, QByteArray> DriveManager::roleNames() const {
    return {
        { NameRole, "name" },
        { DevicePathRole, "devicePath" },
        { MountPointRole, "mountPoint" },
        { SizeFormattedRole, "sizeFormatted" },
        { FsTypeRole, "fsType" },
        { ModelRole, "model" },
        { IsMountedRole, "isMounted" },
        { IsRemovableRole, "isRemovable" },
        { IsSystemRole, "isSystem" },
        { BytesFreeRole, "bytesFree" },
        { BytesTotalRole, "bytesTotal" },
        { FreeSpaceFormattedRole, "freeSpaceFormatted" },
        { IsHiddenRole, "isHidden" }
    };
}

int DriveManager::hiddenCount() const {
    int count = 0;
    for (const auto& d : m_allDrives) {
        if (isDeviceHidden(d.devicePath, d.name, d.isSystem)) ++count;
    }
    return count;
}

void DriveManager::activate() {
    if (++m_activeCount != 1) return;
    m_pollTimer.start();
    if (m_useGlibPump) m_glibPumpTimer.start();
    refresh();
}

void DriveManager::deactivate() {
    if (m_activeCount <= 0) return;
    if (--m_activeCount != 0) return;
    m_pollTimer.stop();
    m_glibPumpTimer.stop();
    m_refreshDebounce.stop();
}

void DriveManager::loadSettings() {
    QSettings settings("astra-wormhole", "wormhole");
    m_hiddenDevices = settings.value("devices/hiddenDevices").toStringList();
    m_shownDevices = settings.value("devices/shownDevices").toStringList();
    m_autoHideSystemDevices = settings.value("devices/autoHideSystemDevices", true).toBool();

    // Explicitly hidden entries always take precedence over stale "shown" overrides.
    for (const QString& entry : std::as_const(m_hiddenDevices))
        m_shownDevices.removeAll(entry);
}

void DriveManager::saveSettings() {
    QSettings settings("astra-wormhole", "wormhole");
    settings.setValue("devices/hiddenDevices", m_hiddenDevices);
    settings.setValue("devices/shownDevices", m_shownDevices);
    settings.setValue("devices/autoHideSystemDevices", m_autoHideSystemDevices);
}

bool DriveManager::deviceIsSystem(const QString& devicePath) const {
    for (const auto& d : m_allDrives) {
        if (d.devicePath == devicePath) return d.isSystem;
    }
    return false;
}

QString DriveManager::mountPointForDevice(const QString& devicePath) const {
    for (const auto& d : m_allDrives) {
        if (d.devicePath == devicePath) return d.mountPoint;
    }
    return {};
}

void DriveManager::setShowHiddenDevices(bool show) {
    if (m_showHiddenDevices != show) {
        m_showHiddenDevices = show;
        applyDeviceFilters();
        emit showHiddenDevicesChanged();
    }
}

void DriveManager::setAutoHideSystemDevices(bool enabled) {
    if (m_autoHideSystemDevices != enabled) {
        const int before = hiddenCount();
        m_autoHideSystemDevices = enabled;
        saveSettings();
        applyDeviceFilters(true);
        emit autoHideSystemDevicesChanged();
        if (before != hiddenCount()) emit hiddenCountChanged();
    }
}

void DriveManager::hideDevice(const QString& devicePath) {
    if (devicePath.isEmpty()) return;

    const int before = hiddenCount();
    m_shownDevices.removeAll(devicePath);
    if (!m_hiddenDevices.contains(devicePath)) {
        m_hiddenDevices.append(devicePath);
    }
    saveSettings();
    applyDeviceFilters(true);
    if (before != hiddenCount()) emit hiddenCountChanged();
}

void DriveManager::unhideDevice(const QString& devicePath, const QString& name, bool isSystem) {
    if (devicePath.isEmpty()) return;

    const int before = hiddenCount();
    const bool systemDevice = isSystem || deviceIsSystem(devicePath);
    m_hiddenDevices.removeAll(devicePath);
    if (!name.isEmpty()) m_hiddenDevices.removeAll(name);
    if (systemDevice) {
        if (!m_shownDevices.contains(devicePath))
            m_shownDevices.append(devicePath);
    } else {
        // Only system devices need a persistent "shown" override; non-system devices
        // become visible simply by not being in m_hiddenDevices.
        m_shownDevices.removeAll(devicePath);
    }
    saveSettings();
    applyDeviceFilters(true);
    if (before != hiddenCount()) emit hiddenCountChanged();
}

void DriveManager::toggleDeviceHidden(const QString& devicePath, const QString& name, bool isSystem) {
    if (isDeviceHidden(devicePath, name, isSystem))
        unhideDevice(devicePath, name, isSystem);
    else
        hideDevice(devicePath);
}

bool DriveManager::isDeviceHidden(const QString& devicePath, const QString& name, bool isSystem) const {
    if (devicePath.isEmpty()) return false;
    if (m_hiddenDevices.contains(devicePath) || (!name.isEmpty() && m_hiddenDevices.contains(name))) return true;
    if (m_shownDevices.contains(devicePath)) return false;
    return m_autoHideSystemDevices && (isSystem || deviceIsSystem(devicePath));
}

void DriveManager::setHiddenDevices(const QStringList& list) {
    const int before = hiddenCount();
    m_hiddenDevices = list;
    m_hiddenDevices.removeAll(QString());
    m_hiddenDevices.removeDuplicates();

    // Keep manual "shown" overrides for unrelated devices, but drop any overrides that
    // conflict with the new hidden list (by device path or legacy display name).
    for (const QString& entry : std::as_const(m_hiddenDevices)) {
        m_shownDevices.removeAll(entry);
        for (const auto& d : std::as_const(m_allDrives)) {
            if (d.devicePath == entry || (!entry.isEmpty() && d.name == entry))
                m_shownDevices.removeAll(d.devicePath);
        }
    }
    saveSettings();
    applyDeviceFilters(true);
    if (before != hiddenCount()) emit hiddenCountChanged();
}

QVariantList DriveManager::allDevices() const {
    QVariantList list;
    for (const auto& d : m_allDrives) {
        QVariantMap map;
        map["name"] = d.name;
        map["devicePath"] = d.devicePath;
        map["mountPoint"] = d.mountPoint;
        map["sizeFormatted"] = d.sizeFormatted;
        map["fsType"] = d.fsType;
        map["model"] = d.model;
        map["isMounted"] = d.isMounted;
        map["isRemovable"] = d.isRemovable;
        map["isSystem"] = d.isSystem;
        map["freeSpaceFormatted"] = (d.bytesTotal > 0)
            ? QString("%1 free of %2").arg(FileUtils::formatSize(d.bytesFree), FileUtils::formatSize(d.bytesTotal))
            : d.sizeFormatted;
        map["isHidden"] = isDeviceHidden(d.devicePath, d.name, d.isSystem);
        list.append(map);
    }
    return list;
}

void DriveManager::applyDeviceFilters(bool hiddenStateChanged) {
    QVector<DriveItem> next;
    next.reserve(m_allDrives.size());
    for (const auto& d : m_allDrives) {
        if (m_showHiddenDevices || !isDeviceHidden(d.devicePath, d.name, d.isSystem)) {
            next.append(d);
        }
    }
    std::stable_sort(next.begin(), next.end(), [](const DriveItem& a, const DriveItem& b) {
        return driveSortKey(a) < driveSortKey(b);
    });

    bool sameOrder = next.size() == m_drives.size();
    if (sameOrder) {
        for (int i = 0; i < next.size(); ++i) {
            if (next.at(i).devicePath != m_drives.at(i).devicePath) {
                sameOrder = false;
                break;
            }
        }
    }

    if (sameOrder) {
        static const QList<int> dataRoles = {
            NameRole, DevicePathRole, MountPointRole, SizeFormattedRole,
            FsTypeRole, ModelRole, IsMountedRole, IsRemovableRole,
            IsSystemRole, BytesFreeRole, BytesTotalRole,
            FreeSpaceFormattedRole, IsHiddenRole,
        };
        for (int i = 0; i < next.size(); ++i) {
            if (next.at(i) == m_drives.at(i)) continue;
            m_drives[i] = next.at(i);
            emit dataChanged(index(i), index(i), dataRoles);
        }
        if (hiddenStateChanged && !m_drives.isEmpty()) {
            emit dataChanged(index(0), index(static_cast<int>(m_drives.size()) - 1), { IsHiddenRole });
        }
        return;
    }

    const int previousCount = static_cast<int>(m_drives.size());
    beginResetModel();
    m_drives = std::move(next);
    endResetModel();
    if (previousCount != static_cast<int>(m_drives.size())) emit countChanged();
}

void DriveManager::refresh() {
    const int generation = m_refreshGeneration.fetchAndAddRelaxed(1) + 1;
    runAsync(this, QtConcurrent::run([]() { return collectDrives(); }),
             [this, generation](const RefreshResult& result) {
                 if (!result.ok || generation != m_refreshGeneration.loadRelaxed()) return;

                 const int previousTotal = static_cast<int>(m_allDrives.size());
                 const int previousHidden = hiddenCount();
                 m_allDrives = result.drives;

                 // Drop stale "shown" overrides that belong to non-system devices.
                 bool prunedShown = false;
                 for (int i = static_cast<int>(m_shownDevices.size()) - 1; i >= 0; --i) {
                     const QString& path = m_shownDevices.at(i);
                     for (const auto& d : m_allDrives) {
                         if (d.devicePath == path && !d.isSystem) {
                             m_shownDevices.removeAt(i);
                             prunedShown = true;
                             break;
                         }
                     }
                 }
                 if (prunedShown) saveSettings();

                 applyDeviceFilters();
                 if (previousTotal != static_cast<int>(m_allDrives.size()))
                     emit totalCountChanged();
                 if (previousHidden != hiddenCount())
                     emit hiddenCountChanged();
             });
}

void DriveManager::mountDevice(const QString& devicePath, int tabIndex) {
    if (devicePath.isEmpty()) return;
    if (m_pendingOperations.contains(devicePath)) {
        emit operationFailed(QCoreApplication::translate("DriveManager", "An operation is already in progress for %1").arg(devicePath));
        return;
    }
    m_pendingOperations.insert(devicePath);

    runAsync(this, QtConcurrent::run([devicePath]() { return mountDeviceBlocking(devicePath); }),
             [this, devicePath, tabIndex](const MountOutcome& outcome) {
                 m_pendingOperations.remove(devicePath);
                 refresh();
                 if (outcome.ok)
                     emit deviceMounted(outcome.mountPoint, tabIndex);
                 else
                     emit operationFailed(outcome.error);
             });
}

void DriveManager::unmountDevice(const QString& devicePath) {
    if (devicePath.isEmpty()) return;
    if (m_pendingOperations.contains(devicePath)) {
        emit operationFailed(QCoreApplication::translate("DriveManager", "An operation is already in progress for %1").arg(devicePath));
        return;
    }
    m_pendingOperations.insert(devicePath);

    runAsync(this, QtConcurrent::run([devicePath]() { return unmountDeviceBlocking(devicePath); }),
             [this, devicePath](const OperationOutcome& outcome) {
                 const QString mountPoint = mountPointForDevice(devicePath);
                 m_pendingOperations.remove(devicePath);
                 refresh();
                 if (outcome.ok)
                     emit deviceUnmounted(devicePath, mountPoint);
                 else
                     emit operationFailed(outcome.error);
             });
}

void DriveManager::ejectDevice(const QString& devicePath) {
    if (devicePath.isEmpty()) return;
    if (m_pendingOperations.contains(devicePath)) {
        emit operationFailed(QCoreApplication::translate("DriveManager", "An operation is already in progress for %1").arg(devicePath));
        return;
    }
    m_pendingOperations.insert(devicePath);

    runAsync(this, QtConcurrent::run([devicePath]() { return ejectDeviceBlocking(devicePath); }),
             [this, devicePath](const OperationOutcome& outcome) {
                 const QString mountPoint = mountPointForDevice(devicePath);
                 m_pendingOperations.remove(devicePath);
                 refresh();
                 if (outcome.ok)
                     emit deviceUnmounted(devicePath, mountPoint);
                 else
                     emit operationFailed(outcome.error);
             });
}

} // namespace wormhole::core
