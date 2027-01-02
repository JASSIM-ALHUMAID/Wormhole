#pragma once

#include <QString>
#include <QtGlobal>

namespace wormhole::core::driveutils {

bool isAtOrUnder(const QString& path, const QString& prefix);
qint64 parseLsblkSize(const QString& size);

// Boot, EFI, and recovery partitions belong to system firmware/OS maintenance and
// are rarely useful in a file picker. Internal FAT volumes of ~EFI size are treated
// the same way even when unlabelled.
bool isSystemPartition(const QString& label, const QString& mountPoint,
                       const QString& fsType, const QString& partType,
                       qint64 sizeBytes, bool isRemovable);

QString displayNameFor(const QString& label, const QString& mountPoint,
                       const QString& model, const QString& deviceName);

QString mountPointFromUdisksOutputs(const QString& out, const QString& err);

} // namespace wormhole::core::driveutils
