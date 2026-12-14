#include "terminal_pty.h"

#include <signal.h>
#include <sys/ioctl.h>
#include <termios.h>
#include <unistd.h>
#include <util.h>

static void close_inherited_descriptors(void) {
    int limit = getdtablesize();
    if (limit > 65536) {
        limit = 65536;
    }
    for (int fd = STDERR_FILENO + 1; fd < limit; fd++) {
        close(fd);
    }
}

static void reset_child_signals(void) {
    sigset_t set;
    sigemptyset(&set);
    sigprocmask(SIG_SETMASK, &set, NULL);
    int signals[] = {SIGCHLD, SIGHUP, SIGINT, SIGQUIT, SIGTERM, SIGALRM, SIGPIPE, SIGTSTP, SIGTTIN, SIGTTOU};
    for (unsigned long i = 0; i < sizeof(signals) / sizeof(signals[0]); i++) {
        signal(signals[i], SIG_DFL);
    }
}

pid_t terminal_pty_spawn(const char *path, char *const argv[], char *const envp[], const char *cwd,
                         unsigned short cols, unsigned short rows, int *out_master) {
    struct winsize size = {.ws_row = rows, .ws_col = cols, .ws_xpixel = 0, .ws_ypixel = 0};
    int master = -1;
    pid_t pid = forkpty(&master, NULL, NULL, &size);
    if (pid < 0) {
        return -1;
    }
    if (pid == 0) {
        reset_child_signals();
        close_inherited_descriptors();
        struct termios attributes;
        if (tcgetattr(STDIN_FILENO, &attributes) == 0) {
            attributes.c_iflag |= IUTF8;
            tcsetattr(STDIN_FILENO, TCSANOW, &attributes);
        }
        if (cwd != NULL) {
            chdir(cwd);
        }
        execve(path, argv, envp);
        _exit(127);
    }
    *out_master = master;
    return pid;
}

int terminal_pty_resize(int fd, unsigned short cols, unsigned short rows, unsigned short width_px,
                        unsigned short height_px) {
    struct winsize size = {.ws_row = rows, .ws_col = cols, .ws_xpixel = width_px, .ws_ypixel = height_px};
    return ioctl(fd, TIOCSWINSZ, &size);
}
