// SPDX-FileCopyrightText: 2026 AminBlg
// SPDX-License-Identifier: GPL-3.0-or-later

// Runs TelephonyClient against a fake PipeWire telephony service. CTest starts
// this under dbus-run-session, so the fake never meets the real service.

#include <QtTest>

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusVirtualObject>

#include "core/telephony/callmodel.h"
#include "core/telephony/telephonyclient.h"

// The reply shapes, named after the D-Bus signature they marshal to.
using Interfaces = QMap<QString, QVariantMap>;
using ManagedObjects = QMap<QDBusObjectPath, Interfaces>; // a{oa{sa{sv}}}
using CallMap = QMap<QDBusObjectPath, QVariantMap>;       // a{oa{sv}}
struct CallStruct {
    QDBusObjectPath path;
    QVariantMap props;
};
using CallArray = QList<CallStruct>; // a(oa{sv})
Q_DECLARE_METATYPE(CallStruct)

QDBusArgument &operator<<(QDBusArgument &arg, const CallStruct &call)
{
    arg.beginStructure();
    arg << call.path << call.props;
    arg.endStructure();
    return arg;
}

const QDBusArgument &operator>>(const QDBusArgument &arg, CallStruct &call)
{
    arg.beginStructure();
    arg >> call.path >> call.props;
    arg.endStructure();
    return arg;
}

namespace {
const QString kService = QStringLiteral("org.pipewire.Telephony");
const QString kRoot = QStringLiteral("/org/pipewire/Telephony");
const QString kGateway = QStringLiteral("/org/pipewire/Telephony/ag1");
} // namespace

class FakeTelephony : public QDBusVirtualObject
{
public:
    QVariant calls;

    QString introspect(const QString &) const override { return {}; }

    bool handleMessage(const QDBusMessage &message, const QDBusConnection &connection) override
    {
        if (message.member() == QLatin1String("GetManagedObjects")) {
            const Interfaces gateway{{QStringLiteral("org.pipewire.Telephony.AudioGateway1"),
                                      {{QStringLiteral("Address"),
                                        QStringLiteral("AA:BB:CC:DD:EE:FF")}}}};
            const ManagedObjects objects{{QDBusObjectPath(kGateway), gateway}};
            return connection.send(message.createReply(QVariant::fromValue(objects)));
        }
        if (message.member() == QLatin1String("GetCalls") && message.path() == kGateway)
            return connection.send(message.createReply(calls));
        return false;
    }
};

class TestCallRefresh : public QObject
{
    Q_OBJECT

private Q_SLOTS:
    void initTestCase()
    {
        qDBusRegisterMetaType<Interfaces>();
        qDBusRegisterMetaType<ManagedObjects>();
        qDBusRegisterMetaType<CallMap>();
        qDBusRegisterMetaType<CallStruct>();
        qDBusRegisterMetaType<CallArray>();
    }

    void readsEveryCallListPipeWireSends_data()
    {
        const QDBusObjectPath ringing(kGateway + QStringLiteral("/call1"));
        const QDBusObjectPath active(kGateway + QStringLiteral("/call2"));
        const QVariantMap ringingProps{
            {QStringLiteral("State"), QStringLiteral("incoming")},
            {QStringLiteral("LineIdentification"), QStringLiteral("+213550000001")}};
        const QVariantMap activeProps{
            {QStringLiteral("State"), QStringLiteral("active")},
            {QStringLiteral("LineIdentification"), QStringLiteral("+213550000002")}};

        QTest::addColumn<QVariant>("calls");
        QTest::newRow("a{oa{sv}}, PipeWire 1.6.10 and older")
            << QVariant::fromValue(CallMap{{ringing, ringingProps}, {active, activeProps}});
        QTest::newRow("a(oa{sv}), PipeWire 1.6.11 and newer")
            << QVariant::fromValue(CallArray{{ringing, ringingProps}, {active, activeProps}});
    }

    void readsEveryCallListPipeWireSends()
    {
        QFETCH(QVariant, calls);

        // A connection of its own, so the client's calls cross the bus.
        QDBusConnection bus = QDBusConnection::connectToBus(QDBusConnection::SessionBus,
                                                            QStringLiteral("fake"));
        FakeTelephony fake;
        fake.calls = calls;
        QVERIFY(bus.registerVirtualObject(kRoot, &fake, QDBusConnection::SubPath));
        // Fails if a real PipeWire owns the name, which means the wrong bus.
        QVERIFY(bus.registerService(kService));

        TelephonyClient client;
        QSignalSpy incoming(&client, &TelephonyClient::incomingCall);
        QTRY_COMPARE(client.calls()->rowCount(), 2);

        QCOMPARE(incoming.count(), 1);
        QCOMPARE(incoming.at(0).at(0).toString(), kGateway + QStringLiteral("/call1"));
        QCOMPARE(incoming.at(0).at(1).toString(), QStringLiteral("+213550000001"));

        QStringList states;
        for (int row = 0; row < client.calls()->rowCount(); ++row)
            states << client.calls()->get(row).value(QStringLiteral("state")).toString();
        states.sort();
        QCOMPARE(states, QStringList({QStringLiteral("active"), QStringLiteral("incoming")}));

        bus.unregisterService(kService);
        bus.unregisterObject(kRoot, QDBusConnection::UnregisterTree);
        QDBusConnection::disconnectFromBus(QStringLiteral("fake"));
    }
};

QTEST_GUILESS_MAIN(TestCallRefresh)
#include "test_callrefresh.moc"
