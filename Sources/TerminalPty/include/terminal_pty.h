#ifndef TERMINAL_PTY_H
#define TERMINAL_PTY_H

#include <sys/types.h>

pid_t terminal_pty_spawn(const char *path, char *const argv[], char *const envp[], const char *cwd,
                         unsigned short cols, unsigned short rows, int *out_master);

int terminal_pty_resize(int fd, unsigned short cols, unsigned short rows, unsigned short width_px,
                        unsigned short height_px);

#endif
