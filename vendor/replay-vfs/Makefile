CC = x86_64-w64-mingw32-gcc
../../raw/replay_vfs.dll: sha256.c
	$(CC) -std=c11 -Wall -Wextra -Werror -Os -shared -s -Wl,--no-insert-timestamp -o $@ $< -lcrypt32
