#include <errno.h>
#include <fcntl.h>
#include <linux/input.h>
#include <linux/kd.h>
#include <linux/uinput.h>
#include <poll.h>
#include <stdio.h>
#include <string.h>
#include <sys/ioctl.h>
#include <unistd.h>

#define MAX_PADS 16
#define NODES 64
#define BITS_LONG (8 * sizeof(unsigned long))

enum { UP, DOWN, LEFT, RIGHT, DIRS };

static const int dir_key[DIRS] = { KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT };

struct pad {
    int fd;
    int node;
    int stick[2];
    int hat[2];
    int button[DIRS];
    int min[2];
    int max[2];
};

static struct pad pads[MAX_PADS];
static int held[DIRS];
static int out = -1;

static int has_bit(const unsigned long *bits, int n)
{
    return (bits[n / BITS_LONG] >> (n % BITS_LONG)) & 1;
}

static int text_mode(void)
{
    int mode = KD_GRAPHICS;
    int fd = open("/dev/tty0", O_RDONLY | O_NOCTTY | O_CLOEXEC);

    if (fd < 0)
        return 0;
    if (ioctl(fd, KDGETMODE, &mode) < 0)
        mode = KD_GRAPHICS;
    close(fd);
    return mode == KD_TEXT;
}

static void emit(int type, int code, int value)
{
    struct input_event ev;

    memset(&ev, 0, sizeof ev);
    ev.type = type;
    ev.code = code;
    ev.value = value;
    if (write(out, &ev, sizeof ev) != (ssize_t)sizeof ev)
        perror("padkeys: write");
}

static void key(int code, int value)
{
    emit(EV_KEY, code, value);
    emit(EV_SYN, SYN_REPORT, 0);
}

static int open_output(void)
{
    static const int keys[] = { KEY_ENTER, KEY_ESC, KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT,
                                KEY_BACKSPACE, KEY_SPACE, KEY_TAB, KEY_PAGEUP, KEY_PAGEDOWN };
    struct uinput_setup setup;
    size_t i;
    int fd = open("/dev/uinput", O_WRONLY | O_CLOEXEC);

    if (fd < 0)
        return -1;
    ioctl(fd, UI_SET_EVBIT, EV_KEY);
    ioctl(fd, UI_SET_EVBIT, EV_REP);
    for (i = 0; i < sizeof keys / sizeof keys[0]; i++)
        ioctl(fd, UI_SET_KEYBIT, keys[i]);
    memset(&setup, 0, sizeof setup);
    setup.id.bustype = BUS_VIRTUAL;
    snprintf(setup.name, sizeof setup.name, "LightyOS gamepad keys");
    if (ioctl(fd, UI_DEV_SETUP, &setup) < 0 || ioctl(fd, UI_DEV_CREATE) < 0) {
        close(fd);
        return -1;
    }
    return fd;
}

static void add_pad(int node)
{
    unsigned long bits[KEY_MAX / BITS_LONG + 1];
    struct input_absinfo info;
    char path[64];
    int i, fd, axis;

    for (i = 0; i < MAX_PADS; i++)
        if (pads[i].fd >= 0 && pads[i].node == node)
            return;
    for (i = 0; i < MAX_PADS && pads[i].fd >= 0; i++)
        ;
    if (i == MAX_PADS)
        return;
    snprintf(path, sizeof path, "/dev/input/event%d", node);
    fd = open(path, O_RDONLY | O_NONBLOCK | O_CLOEXEC);
    if (fd < 0)
        return;
    memset(bits, 0, sizeof bits);
    if (ioctl(fd, EVIOCGBIT(EV_KEY, sizeof bits), bits) < 0 || !has_bit(bits, BTN_SOUTH)) {
        close(fd);
        return;
    }
    memset(&pads[i], 0, sizeof pads[i]);
    pads[i].fd = fd;
    pads[i].node = node;
    for (axis = 0; axis < 2; axis++) {
        if (ioctl(fd, EVIOCGABS(axis == 0 ? ABS_X : ABS_Y), &info) == 0) {
            pads[i].min[axis] = info.minimum;
            pads[i].max[axis] = info.maximum;
        }
    }
}

static int tilt(int value, int min, int max, int current)
{
    long half = ((long)max - min) / 2;
    long offset = (long)value - min - half;
    long limit;

    if (half <= 0)
        return 0;
    limit = half * (current ? 40 : 60) / 100;
    if (offset > limit)
        return 1;
    if (offset < -limit)
        return -1;
    return 0;
}

static void update_dirs(void)
{
    int want[DIRS] = { 0 };
    int i, d;

    for (i = 0; i < MAX_PADS; i++) {
        const struct pad *p = &pads[i];

        if (p->fd < 0)
            continue;
        want[LEFT] |= p->button[LEFT] || p->stick[0] < 0 || p->hat[0] < 0;
        want[RIGHT] |= p->button[RIGHT] || p->stick[0] > 0 || p->hat[0] > 0;
        want[UP] |= p->button[UP] || p->stick[1] < 0 || p->hat[1] < 0;
        want[DOWN] |= p->button[DOWN] || p->stick[1] > 0 || p->hat[1] > 0;
    }
    for (d = 0; d < DIRS; d++) {
        if (want[d] && !held[d] && text_mode()) {
            key(dir_key[d], 1);
            held[d] = 1;
        } else if (!want[d] && held[d]) {
            key(dir_key[d], 0);
            held[d] = 0;
        }
    }
}

static int button_key(int code)
{
    switch (code) {
    case BTN_SOUTH:
    case BTN_START:
        return KEY_ENTER;
    case BTN_EAST:
        return KEY_ESC;
    case BTN_NORTH:
        return KEY_BACKSPACE;
    case BTN_WEST:
        return KEY_SPACE;
    case BTN_SELECT:
        return KEY_TAB;
    case BTN_TL:
        return KEY_PAGEUP;
    case BTN_TR:
        return KEY_PAGEDOWN;
    default:
        return 0;
    }
}

static void handle(struct pad *p, const struct input_event *ev)
{
    int code;

    if (ev->type == EV_KEY) {
        if (ev->code >= BTN_DPAD_UP && ev->code <= BTN_DPAD_RIGHT) {
            p->button[ev->code - BTN_DPAD_UP] = ev->value != 0;
        } else if (ev->value == 1 && (code = button_key(ev->code)) != 0 && text_mode()) {
            key(code, 1);
            key(code, 0);
        }
    } else if (ev->type == EV_ABS) {
        if (ev->code == ABS_X)
            p->stick[0] = tilt(ev->value, p->min[0], p->max[0], p->stick[0]);
        else if (ev->code == ABS_Y)
            p->stick[1] = tilt(ev->value, p->min[1], p->max[1], p->stick[1]);
        else if (ev->code == ABS_HAT0X)
            p->hat[0] = ev->value;
        else if (ev->code == ABS_HAT0Y)
            p->hat[1] = ev->value;
    }
}

int main(void)
{
    struct pollfd fds[MAX_PADS];
    int owner[MAX_PADS];
    int i, n, node;

    for (i = 0; i < MAX_PADS; i++)
        pads[i].fd = -1;
    out = open_output();
    if (out < 0) {
        perror("padkeys: uinput");
        return 1;
    }
    for (;;) {
        for (node = 0; node < NODES; node++)
            add_pad(node);
        n = 0;
        for (i = 0; i < MAX_PADS; i++) {
            if (pads[i].fd < 0)
                continue;
            fds[n].fd = pads[i].fd;
            fds[n].events = POLLIN;
            fds[n].revents = 0;
            owner[n++] = i;
        }
        if (poll(fds, n, 1000) < 0 && errno != EINTR)
            return 1;
        for (i = 0; i < n; i++) {
            struct pad *p = &pads[owner[i]];
            struct input_event ev;
            ssize_t got;

            if (!fds[i].revents)
                continue;
            while ((got = read(p->fd, &ev, sizeof ev)) == (ssize_t)sizeof ev) {
                handle(p, &ev);
                update_dirs();
            }
            if ((got < 0 && errno != EAGAIN) || (fds[i].revents & (POLLERR | POLLHUP))) {
                close(p->fd);
                p->fd = -1;
                update_dirs();
            }
        }
    }
}
