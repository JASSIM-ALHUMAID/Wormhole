#include "driveutils.hpp"

#include <QCoreApplication>
#include <QFileInfo>
#include <QHash>
#include <QRegularExpression>
#include <QSet>

namespace wormhole::core::driveutils {

bool isAtOrUnder(const QString& path, const QString& prefix) {
    if (prefix.endsWith(QLatin1Char('/')))
        return path.startsWith(prefix);
    return path == prefix || path.startsWith(prefix + QLatin1Char('/'));
}

qint64 parseLsblkSize(const QString& size) {
    static const QRegularExpression re(QStringLiteral(R"(^([\d.,]+)\s*([KMGTPE]?)(?:i?B)?$)"),
                                       QRegularExpression::CaseInsensitiveOption);
    const auto match = re.match(size.trimmed());
    if (!match.hasMatch()) return 0;

    QString number = match.captured(1);
    number.replace(QLatin1Char(','), QLatin1Char('.'));
    bool ok = false;
    const double value = number.toDouble(&ok);
    if (!ok) return 0;

    static const QHash<QString, qint64> units = {
        { QString(), 1 },
        { QStringLiteral("K"), 1024LL },
        { QStringLiteral("M"), 1024LL * 1024 },
        { QStringLiteral("G"), 1024LL * 1024 * 1024 },
        { QStringLiteral("T"), 1024LL * 1024 * 1024 * 1024 },
        { QStringLiteral("P"), 1024LL * 1024 * 1024 * 1024 * 1024 },
        { QStringLiteral("E"), 1024LL * 1024 * 1024 * 1024 * 1024 * 1024 },
    };
    return static_cast<qint64>(value * units.value(match.captured(2).toUpper(), 1));
}

bool isSystemPartition(const QString& label, const QString& mountPoint,
                       const QString& fsType, const QString& partType,
                       qint64 sizeBytes, bool isRemovable) {
    const QString lowerLabel = label.trimmed().toLower();
    const QString lowerMount = mountPoint.toLower();
    const QString lowerFs = fsType.trimmed().toLower();

    if (!isRemovable) {
        if (isAtOrUnder(lowerMount, QStringLiteral("/boot")) ||
            isAtOrUnder(lowerMount, QStringLiteral("/efi"))) {
            return true;
        }

        const QString lowerPartType = partType.trimmed().toLower();
        static const QSet<QString> systemPartTypes = {
            QStringLiteral("c12a7328-f81f-11d2-ba4b-00a0c93ec93b"), // EFI System
            QStringLiteral("de94bba4-06d1-4d40-a16a-bfd50179d6ac"), // Windows recovery
            QStringLiteral("e3c9e316-0b5c-4db8-817d-f92df00215ae"), // Microsoft reserved
            QStringLiteral("21686148-6449-6e6f-744e-656564454649"), // BIOS boot
            QStringLiteral("0xef"),                                  // MBR EFI System
            QStringLiteral("0x27"),                                  // MBR Windows recovery
            QStringLiteral("0x12"),                                  // MBR Compaq diagnostics
        };
        if (systemPartTypes.contains(lowerPartType)) return true;

        static const QRegularExpression hintRe(
            QStringLiteral(R"((^|[^a-z0-9])(winre|recovery|system_drv|efi|esp|msr|microsoft reserved|diag|bootmgr)([^a-z0-9]|$))"),
            QRegularExpression::CaseInsensitiveOption);
        if (hintRe.match(lowerLabel).hasMatch()) return true;

        const bool fat = lowerFs == QLatin1String("vfat") || lowerFs == QLatin1String("fat") ||
                         lowerFs == QLatin1String("fat32") || lowerFs == QLatin1String("fat16") ||
                         lowerFs == QLatin1String("fat12");
        if (fat && sizeBytes > 0 && sizeBytes <= 600LL * 1024 * 1024) return true;
    }

    return false;
}

QString displayNameFor(const QString& label, const QString& mountPoint,
                       const QString& model, const QString& deviceName) {
    if (!label.trimmed().isEmpty()) return label.trimmed();

    if (!mountPoint.isEmpty()) {
        if (mountPoint == QLatin1String("/")) {
            return QCoreApplication::translate("DriveManager", "System");
        }
        if (!isAtOrUnder(mountPoint, QStringLiteral("/boot")) &&
            !isAtOrUnder(mountPoint, QStringLiteral("/efi"))) {
            const QString base = QFileInfo(mountPoint).fileName();
            if (!base.isEmpty()) return base;
        }
    }

    if (!model.trimmed().isEmpty()) return model.trimmed();
    return deviceName;
}

QString mountPointFromUdisksOutputs(const QString& out, const QString& err) {
    static const QRegularExpression outRe(QStringLiteral(R"(\bat\s+(.+?)\s*$)"));
    static const QRegularExpression errRe(QStringLiteral(R"(already mounted at [`']([^`']+)[`'])"));

    QString mountPoint;

    const auto outMatch = outRe.match(out.trimmed());
    if (outMatch.hasMatch()) {
        mountPoint = outMatch.captured(1).trimmed();
        if (mountPoint.endsWith(QLatin1Char('.'))) mountPoint.chop(1);
    } else {
        const auto errMatch = errRe.match(err);
        if (errMatch.hasMatch())
            mountPoint = errMatch.captured(1).trimmed();
    }

    return mountPoint.trimmed();
}

} // namespace wormhole::core::driveutils
