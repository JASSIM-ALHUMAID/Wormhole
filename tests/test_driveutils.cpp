#include <QTest>

#include "core/driveutils.hpp"

namespace driveutils = wormhole::core::driveutils;

class TestDriveUtils : public QObject {
    Q_OBJECT

private slots:
    void isAtOrUnderRespectsPathBoundaries();
    void parseLsblkSize_data();
    void parseLsblkSize();
    void isSystemPartition_data();
    void isSystemPartition();
    void displayNameFor_data();
    void displayNameFor();
    void mountPointFromUdisksOutputs_data();
    void mountPointFromUdisksOutputs();
};

void TestDriveUtils::isAtOrUnderRespectsPathBoundaries() {
    QVERIFY(driveutils::isAtOrUnder(QStringLiteral("/boot"), QStringLiteral("/boot")));
    QVERIFY(driveutils::isAtOrUnder(QStringLiteral("/boot/efi"), QStringLiteral("/boot")));
    QVERIFY(driveutils::isAtOrUnder(QStringLiteral("/boot/efi"), QStringLiteral("/boot/")));
    QVERIFY(!driveutils::isAtOrUnder(QStringLiteral("/bootloader"), QStringLiteral("/boot")));
    QVERIFY(!driveutils::isAtOrUnder(QStringLiteral("/efi-stuff"), QStringLiteral("/efi")));
    QVERIFY(!driveutils::isAtOrUnder(QString(), QStringLiteral("/boot")));
}

void TestDriveUtils::parseLsblkSize_data() {
    QTest::addColumn<QString>("input");
    QTest::addColumn<qint64>("expected");

    QTest::newRow("bytes") << QStringLiteral("512B") << 512LL;
    QTest::newRow("kilobytes") << QStringLiteral("450K") << 450LL * 1024;
    QTest::newRow("megabytes") << QStringLiteral("600M") << 600LL * 1024 * 1024;
    QTest::newRow("gigabytes") << QStringLiteral("1.8T") << static_cast<qint64>(1.8 * 1024.0 * 1024 * 1024 * 1024);
    QTest::newRow("comma decimal") << QStringLiteral("476,9G")
                                   << static_cast<qint64>(476.9 * 1024.0 * 1024 * 1024);
    QTest::newRow("with spaces") << QStringLiteral(" 16 MiB ") << 16LL * 1024 * 1024;
    QTest::newRow("empty") << QString() << 0LL;
    QTest::newRow("invalid") << QStringLiteral("unknown") << 0LL;
}

void TestDriveUtils::parseLsblkSize() {
    QFETCH(QString, input);
    QFETCH(qint64, expected);
    QCOMPARE(driveutils::parseLsblkSize(input), expected);
}

void TestDriveUtils::isSystemPartition_data() {
    QTest::addColumn<QString>("label");
    QTest::addColumn<QString>("mountPoint");
    QTest::addColumn<QString>("fsType");
    QTest::addColumn<QString>("partType");
    QTest::addColumn<qint64>("sizeBytes");
    QTest::addColumn<bool>("isRemovable");
    QTest::addColumn<bool>("expected");

    QTest::newRow("boot mount") << QString() << QStringLiteral("/boot") << QStringLiteral("ext4")
                                << QString() << 1024LL * 1024 * 1024 << false << true;
    QTest::newRow("removable boot mount") << QString() << QStringLiteral("/boot") << QStringLiteral("ext4")
                                          << QString() << 1024LL * 1024 * 1024 << true << false;
    QTest::newRow("boot/efi mount") << QString() << QStringLiteral("/boot/efi") << QStringLiteral("vfat")
                                    << QString() << 512LL * 1024 * 1024 << false << true;
    QTest::newRow("efi gpt type") << QString() << QString() << QStringLiteral("vfat")
                                  << QStringLiteral("C12A7328-F81F-11D2-BA4B-00A0C93EC93B")
                                  << 512LL * 1024 * 1024 << false << true;
    QTest::newRow("windows recovery") << QStringLiteral("Recovery") << QString() << QStringLiteral("ntfs")
                                      << QString() << 1024LL * 1024 * 1024 << false << true;
    QTest::newRow("small internal fat") << QString() << QString() << QStringLiteral("vfat")
                                        << QString() << 100LL * 1024 * 1024 << false << true;
    QTest::newRow("small removable fat") << QString() << QString() << QStringLiteral("vfat")
                                         << QString() << 100LL * 1024 * 1024 << true << false;
    QTest::newRow("regular internal data") << QStringLiteral("Data") << QStringLiteral("/mnt/data")
                                           << QStringLiteral("ext4") << QStringLiteral("0x83")
                                           << 1024LL * 1024 * 1024 << false << false;
    QTest::newRow("bootlike prefix") << QString() << QStringLiteral("/bootloader") << QStringLiteral("ext4")
                                     << QString() << 1024LL * 1024 * 1024 << false << false;
}

void TestDriveUtils::isSystemPartition() {
    QFETCH(QString, label);
    QFETCH(QString, mountPoint);
    QFETCH(QString, fsType);
    QFETCH(QString, partType);
    QFETCH(qint64, sizeBytes);
    QFETCH(bool, isRemovable);
    QFETCH(bool, expected);

    QCOMPARE(driveutils::isSystemPartition(label, mountPoint, fsType, partType, sizeBytes, isRemovable), expected);
}

void TestDriveUtils::displayNameFor_data() {
    QTest::addColumn<QString>("label");
    QTest::addColumn<QString>("mountPoint");
    QTest::addColumn<QString>("model");
    QTest::addColumn<QString>("deviceName");
    QTest::addColumn<QString>("expected");

    QTest::newRow("label wins") << QStringLiteral(" My Disk ") << QStringLiteral("/mnt/disk")
                                << QStringLiteral("Model") << QStringLiteral("sdb1")
                                << QStringLiteral("My Disk");
    QTest::newRow("root") << QString() << QStringLiteral("/") << QStringLiteral("Model")
                          << QStringLiteral("sda1") << QStringLiteral("System");
    QTest::newRow("mount basename") << QString() << QStringLiteral("/home/user/Documents")
                                    << QStringLiteral("Model") << QStringLiteral("sda1")
                                    << QStringLiteral("Documents");
    QTest::newRow("model fallback") << QString() << QStringLiteral("/boot") << QStringLiteral(" Model ")
                                    << QStringLiteral("sda1") << QStringLiteral("Model");
    QTest::newRow("device fallback") << QString() << QString() << QString() << QStringLiteral("sda1")
                                     << QStringLiteral("sda1");
}

void TestDriveUtils::displayNameFor() {
    QFETCH(QString, label);
    QFETCH(QString, mountPoint);
    QFETCH(QString, model);
    QFETCH(QString, deviceName);
    QFETCH(QString, expected);

    QCOMPARE(driveutils::displayNameFor(label, mountPoint, model, deviceName), expected);
}

void TestDriveUtils::mountPointFromUdisksOutputs_data() {
    QTest::addColumn<QString>("out");
    QTest::addColumn<QString>("err");
    QTest::addColumn<QString>("expected");

    QTest::newRow("mounted output")
        << QStringLiteral("Mounted /dev/sdb1 at /run/media/user/My Drive\n") << QString()
        << QStringLiteral("/run/media/user/My Drive");
    QTest::newRow("mounted output trailing period")
        << QStringLiteral("Mounted /dev/sdb1 at /mnt/disk.\n") << QString()
        << QStringLiteral("/mnt/disk");
    QTest::newRow("already mounted backtick")
        << QString()
        << QStringLiteral("Error: already mounted at `/run/media/user/disk'")
        << QStringLiteral("/run/media/user/disk");
    QTest::newRow("already mounted single quote")
        << QString()
        << QStringLiteral("already mounted at '/run/media/user/disk'")
        << QStringLiteral("/run/media/user/disk");
    QTest::newRow("no match") << QStringLiteral("unexpected output") << QStringLiteral("other error")
                              << QString();
}

void TestDriveUtils::mountPointFromUdisksOutputs() {
    QFETCH(QString, out);
    QFETCH(QString, err);
    QFETCH(QString, expected);

    QCOMPARE(driveutils::mountPointFromUdisksOutputs(out, err), expected);
}

QTEST_MAIN(TestDriveUtils)
#include "test_driveutils.moc"
