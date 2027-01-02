#pragma once

#include <QAbstractListModel>
#include <QAtomicInt>
#include <QFileSystemWatcher>
#include <QJSEngine>
#include <QObject>
#include <QQmlEngine>
#include <QSet>
#include <QString>
#include <QTimer>
#include <QVector>
#include <qqmlintegration.h>

struct _GVolumeMonitor;

namespace wormhole::core {

struct DriveItem {
    QString name;
    QString devicePath;
    QString mountPoint;
    QString sizeFormatted;
    QString fsType;
    QString model;
    bool isMounted = false;
    bool isRemovable = false;
    bool isSystem = false;
    qint64 bytesFree = 0;
    qint64 bytesTotal = 0;

    bool operator==(const DriveItem&) const = default;
};

class DriveManager : public QAbstractListModel {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(int count READ count NOTIFY countChanged)
    Q_PROPERTY(int totalCount READ totalCount NOTIFY totalCountChanged)
    Q_PROPERTY(int hiddenCount READ hiddenCount NOTIFY hiddenCountChanged)
    Q_PROPERTY(bool showHiddenDevices READ showHiddenDevices WRITE setShowHiddenDevices NOTIFY showHiddenDevicesChanged)
    Q_PROPERTY(bool autoHideSystemDevices READ autoHideSystemDevices WRITE setAutoHideSystemDevices NOTIFY autoHideSystemDevicesChanged)

public:
    enum DriveRoles {
        NameRole = Qt::UserRole + 1,
        DevicePathRole,
        MountPointRole,
        SizeFormattedRole,
        FsTypeRole,
        ModelRole,
        IsMountedRole,
        IsRemovableRole,
        IsSystemRole,
        BytesFreeRole,
        BytesTotalRole,
        FreeSpaceFormattedRole,
        IsHiddenRole
    };
    Q_ENUM(DriveRoles)

    static DriveManager* instance();
    static DriveManager* create(QQmlEngine* = nullptr, QJSEngine* = nullptr) {
        return instance();
    }

    explicit DriveManager(QObject* parent);
    ~DriveManager() override;

    int rowCount(const QModelIndex& parent = QModelIndex()) const override;
    QVariant data(const QModelIndex& index, int role = Qt::DisplayRole) const override;
    QHash<int, QByteArray> roleNames() const override;

    int count() const { return static_cast<int>(m_drives.size()); }
    int totalCount() const { return static_cast<int>(m_allDrives.size()); }
    int hiddenCount() const;

    [[nodiscard]] bool showHiddenDevices() const { return m_showHiddenDevices; }
    void setShowHiddenDevices(bool show);

    [[nodiscard]] bool autoHideSystemDevices() const { return m_autoHideSystemDevices; }
    void setAutoHideSystemDevices(bool enabled);

    Q_INVOKABLE void refresh();
    Q_INVOKABLE void activate();
    Q_INVOKABLE void deactivate();
    Q_INVOKABLE void mountDevice(const QString& devicePath, int tabIndex = 0);
    Q_INVOKABLE void unmountDevice(const QString& devicePath);
    Q_INVOKABLE void ejectDevice(const QString& devicePath);
    Q_INVOKABLE bool isDeviceBusy(const QString& devicePath) const { return m_pendingOperations.contains(devicePath); }

    Q_INVOKABLE void hideDevice(const QString& devicePath);
    Q_INVOKABLE void unhideDevice(const QString& devicePath, const QString& name = QString(), bool isSystem = false);
    Q_INVOKABLE void toggleDeviceHidden(const QString& devicePath, const QString& name = QString(), bool isSystem = false);
    Q_INVOKABLE bool isDeviceHidden(const QString& devicePath, const QString& name = QString(), bool isSystem = false) const;
    Q_INVOKABLE QStringList hiddenDevices() const { return m_hiddenDevices; }
    Q_INVOKABLE void setHiddenDevices(const QStringList& list);
    Q_INVOKABLE QVariantList allDevices() const;

signals:
    void countChanged();
    void totalCountChanged();
    void hiddenCountChanged();
    void showHiddenDevicesChanged();
    void autoHideSystemDevicesChanged();
    void deviceMounted(const QString& mountPoint, int tabIndex);
    void deviceUnmounted(const QString& devicePath, const QString& mountPoint);
    void operationFailed(const QString& error);

private:
    static void onVolumeMonitorEvent(void* monitor, void* changedObject, void* userData);
    void scheduleRefresh();
    void applyDeviceFilters(bool hiddenStateChanged = false);
    bool deviceIsSystem(const QString& devicePath) const;
    QString mountPointForDevice(const QString& devicePath) const;
    void loadSettings();
    void saveSettings();

    QVector<DriveItem> m_allDrives;
    QVector<DriveItem> m_drives;
    QStringList m_hiddenDevices;
    QStringList m_shownDevices;
    QSet<QString> m_pendingOperations;
    bool m_showHiddenDevices = false;
    bool m_autoHideSystemDevices = true;
    bool m_useGlibPump = false;
    int m_activeCount = 0;
    QFileSystemWatcher m_mountWatcher;
    QTimer m_refreshDebounce;
    QTimer m_pollTimer;
    QTimer m_glibPumpTimer;
    _GVolumeMonitor* m_volumeMonitor = nullptr;
    QAtomicInt m_refreshGeneration = 0;
};

} // namespace wormhole::core
