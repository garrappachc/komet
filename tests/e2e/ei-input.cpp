// Injects real pointer input into the KWin on the current session bus via libei.
// Usage: ei-input move X Y | click|press|release left|right|middle | scroll up|down | sleep MS ...
//        (logical px)
//        ei-input < commands     (one long-lived device; same commands, one or more per line;
//                                  prints "ready" once set up and "done" after each line)
// Keep one process for a whole scenario: each connection adds and removes a pointer device,
// and with no other pointer the seat drops its pointer capability, so clients never get leave.
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusUnixFileDescriptor>
#include <QThread>
#include <iostream>
#include <string>
#include <libei.h>
#include <linux/input-event-codes.h>
#include <poll.h>
#include <unistd.h>

static ei_device *pointer = nullptr, *buttons = nullptr, *wheel = nullptr;

static void pump(ei *ei, int timeoutMs)
{
    pollfd p{ei_get_fd(ei), POLLIN, 0};
    poll(&p, 1, timeoutMs);
    ei_dispatch(ei);
    while (ei_event *ev = ei_get_event(ei)) {
        switch (ei_event_get_type(ev)) {
        case EI_EVENT_SEAT_ADDED:
            ei_seat_bind_capabilities(ei_event_get_seat(ev), EI_DEVICE_CAP_POINTER_ABSOLUTE, EI_DEVICE_CAP_BUTTON, EI_DEVICE_CAP_SCROLL, nullptr);
            break;
        case EI_EVENT_DEVICE_RESUMED: {
            ei_device *d = ei_event_get_device(ev);
            if (ei_device_has_capability(d, EI_DEVICE_CAP_POINTER_ABSOLUTE) && !pointer) {
                pointer = ei_device_ref(d);
                ei_device_start_emulating(pointer, 1);
            }
            if (ei_device_has_capability(d, EI_DEVICE_CAP_SCROLL) && !wheel) {
                wheel = ei_device_ref(d);
                if (wheel != pointer) {
                    ei_device_start_emulating(wheel, 1);
                }
            }
            if (ei_device_has_capability(d, EI_DEVICE_CAP_BUTTON) && !buttons) {
                buttons = ei_device_ref(d);
                if (buttons != pointer) {
                    ei_device_start_emulating(buttons, 1);
                }
            }
            break;
        }
        case EI_EVENT_DISCONNECT:
            qFatal("EIS disconnected");
        default:
            break;
        }
        ei_event_unref(ev);
    }
}

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    auto msg = QDBusMessage::createMethodCall("org.kde.KWin", "/org/kde/KWin/EIS/RemoteDesktop", "org.kde.KWin.EIS.RemoteDesktop", "connectToEIS");
    msg << 7; // keyboard | pointer | touch
    const QDBusMessage reply = QDBusConnection::sessionBus().call(msg);
    if (reply.type() != QDBusMessage::ReplyMessage) {
        qFatal("connectToEIS: %s", qPrintable(reply.errorMessage()));
    }
    const int fd = dup(reply.arguments().at(0).value<QDBusUnixFileDescriptor>().fileDescriptor());

    ei *ei = ei_new_sender(nullptr);
    ei_configure_name(ei, "komet-e2e");
    if (ei_setup_backend_fd(ei, fd) != 0) {
        qFatal("ei_setup_backend_fd failed");
    }
    for (int i = 0; i < 100 && !(pointer && buttons); ++i) {
        pump(ei, 50);
    }
    if (!pointer || !buttons) {
        qFatal("no absolute pointer/button device from EIS");
    }

    auto run = [&](const QList<QByteArray> &args) {
        for (qsizetype i = 0; i < args.size(); ++i) {
            const QByteArray &cmd = args[i];
            if (cmd == "move" && i + 2 < args.size()) {
                ei_device_pointer_motion_absolute(pointer, args[i + 1].toDouble(), args[i + 2].toDouble());
                ei_device_frame(pointer, ei_now(ei));
                i += 2;
            } else if ((cmd == "click" || cmd == "press" || cmd == "release") && i + 1 < args.size()) {
                const QByteArray &b = args[++i];
                const uint32_t code = b == "right" ? BTN_RIGHT : b == "middle" ? BTN_MIDDLE : BTN_LEFT;
                for (bool down : {true, false}) {
                    if ((cmd == "press" && !down) || (cmd == "release" && down)) {
                        continue;
                    }
                    ei_device_button_button(buttons, code, down);
                    ei_device_frame(buttons, ei_now(ei));
                    pump(ei, 30);
                }
            } else if (cmd == "scroll" && i + 1 < args.size() && wheel) {
                ei_device_scroll_discrete(wheel, 0, args[++i] == "up" ? -120 : 120); // one notch
                ei_device_frame(wheel, ei_now(ei));
            } else if (cmd == "sleep" && i + 1 < args.size()) {
                QThread::msleep(args[++i].toInt());
            } else {
                qFatal("bad command: %s", cmd.constData());
            }
            pump(ei, 10);
        }
    };

    if (argc > 1) {
        QList<QByteArray> args;
        for (int i = 1; i < argc; ++i) {
            args << argv[i];
        }
        run(args);
    } else {
        std::cout << "ready" << std::endl;
        for (std::string line; std::getline(std::cin, line);) {
            run(QByteArray::fromStdString(line).simplified().split(' '));
            std::cout << "done" << std::endl;
        }
    }
    pump(ei, 50);
    ei_unref(ei);
    return 0;
}
