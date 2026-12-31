/* execve para una app de Android, que no deja ejecutar archivos de la carpeta personal pero sí abrirlos con
 * linker64. Lo incluyen el port de bash y la musl de claude-code, que antes definen aurx_sys(número, ...): una llamada al
 * sistema que devuelve -errno si falla. No reserva memoria: se usa entre vfork y execve. */
#include <elf.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <string.h>
#include <sys/syscall.h>
#include <unistd.h>

#ifndef AURX_ABRIR /* en las pruebas, qemu */
#define AURX_ABRIR "/system/bin/linker64"
#endif
#ifndef AURX_MAQUINA
#define AURX_MAQUINA EM_AARCH64
#endif
#define MAX_ARGS 8192

static const char *const opener[] = { AURX_ABRIR };
#define OPENER_WORDS (sizeof opener / sizeof *opener)

static int exists(const char *path)
{
	return aurx_sys(SYS_faccessat, AT_FDCWD, path, F_OK) == 0;
}

/* Busca un programa en el PATH que va a tener. */
static int search(const char *name, char *const envp[], char *found)
{
	const char *path = 0;
	for (size_t i=0; envp && envp[i]; i++)
		if (!strncmp(envp[i], "PATH=", 5)) path = envp[i]+5;
	if (!path) path = "/system/bin";
	size_t length = strlen(name);
	while (*path) {
		size_t part = strcspn(path, ":");
		if (part && part+length+2 <= PATH_MAX) {
			memcpy(found, path, part);
			found[part] = '/';
			strcpy(found+part+1, name);
			if (exists(found)) return 1;
		}
		path += part + (path[part]==':');
	}
	return 0;
}

static int is_musl(int fd, const Elf64_Ehdr *header)
{
	Elf64_Phdr phdr;
	char interpreter[64];
	for (int i=0; i<header->e_phnum && i<64; i++) {
		if (aurx_sys(SYS_pread64, fd, &phdr, sizeof phdr, header->e_phoff+i*sizeof phdr) != sizeof phdr) return 0;
		if (phdr.p_type != PT_INTERP) continue;
		long n = aurx_sys(SYS_pread64, fd, interpreter, sizeof interpreter-1, phdr.p_offset);
		if (n <= 0) return 0;
		interpreter[n] = 0;
		return !!strstr(interpreter, "ld-musl");
	}
	return 0;
}

static int run(const char *path, char *const argv[], char *const envp[], const char *loader, int depth);

static int run_elf(int fd, const char *head, const char *path, char *const argv[], char *const envp[], const char *loader, size_t argc)
{
	const Elf64_Ehdr *header = (const void *)head;
	int musl = is_musl(fd, header);
	aurx_sys(SYS_close, fd);
	if (header->e_machine != AURX_MAQUINA || (musl && !(loader && loader[0]))) return -ENOEXEC;
	const char *list[OPENER_WORDS+argc+6];
	size_t n = 0;
	for (; n<OPENER_WORDS; n++) list[n] = opener[n];
	if (musl) {
		list[n++] = loader;
		list[n++] = "--argv0";
		list[n++] = argc ? argv[0] : path;
	}
	list[n++] = path;
	for (size_t i=1; i<argc; i++) list[n++] = argv[i];
	list[n] = 0;
	return aurx_sys(SYS_execve, list[0], list, envp);
}

static int run_script(char *head, const char *path, char *const argv[], char *const envp[], const char *loader, size_t argc, int depth)
{
	char found[PATH_MAX];
	head[strcspn(head, "\n")] = 0;
	char *interpreter = head+2 + strspn(head+2, " \t");
	char *argument = interpreter + strcspn(interpreter, " \t");
	if (*argument) {
		*argument++ = 0;
		argument += strspn(argument, " \t");
		for (size_t end=strlen(argument); end && strchr(" \t\r", argument[end-1]); ) argument[--end] = 0;
	}
	if (!*interpreter) return -ENOEXEC;
	const char *base = strrchr(interpreter, '/');
	base = base ? base+1 : interpreter;
	if (!strcmp(base, "env") && *argument) {
		if (!strncmp(argument, "-S", 2)) argument += 2 + strspn(argument+2, " \t");
		interpreter = argument;
		argument += strcspn(argument, " \t");
		if (*argument) {
			*argument++ = 0;
			argument += strspn(argument, " \t");
		}
		if (!search(interpreter, envp, found)) return -ENOENT;
		interpreter = found;
	} else if (!exists(interpreter)) {
		/* /bin/bash, /usr/bin/python3…: en Android están en otra carpeta. */
		if (!search(base, envp, found)) return -ENOENT;
		interpreter = found;
	}
	char *list[argc+4];
	size_t n = 0;
	list[n++] = interpreter;
	if (*argument) list[n++] = argument;
	list[n++] = (char *)path;
	for (size_t i=1; i<argc; i++) list[n++] = argv[i];
	list[n] = 0;
	return run(interpreter, list, envp, loader, depth+1);
}

/* Como execve, pero devuelve -errno. loader es el cargador de los programas con musl. */
static int run(const char *path, char *const argv[], char *const envp[], const char *loader, int depth)
{
	char found[PATH_MAX], head[256];
	int error = aurx_sys(SYS_execve, path, argv, envp);
	if (error != -EACCES && error != -ENOEXEC && error != -ENOENT) return error;
	if (depth > 4) return -ELOOP;
	if (error == -ENOENT && !exists(path)) {
		const char *base = strrchr(path, '/');
		if (!base || (strncmp(path, "/bin/", 5) && strncmp(path, "/usr/", 5)) || !search(base+1, envp, found))
			return error;
		return run(found, argv, envp, loader, depth+1);
	}
	size_t argc = 0;
	while (argv && argv[argc]) argc++;
	if (argc > MAX_ARGS) return -E2BIG;
	int fd = aurx_sys(SYS_openat, AT_FDCWD, path, O_RDONLY|O_CLOEXEC);
	if (fd < 0) return error;
	long n = aurx_sys(SYS_pread64, fd, head, sizeof head-1, 0);
	head[n>0 ? n : 0] = 0;
	if (n >= (long)sizeof(Elf64_Ehdr) && !memcmp(head, ELFMAG, SELFMAG)) {
		int result = run_elf(fd, head, path, argv, envp, loader, argc);
		return result == -ENOEXEC ? error : result;
	}
	aurx_sys(SYS_close, fd);
	/* Sin permiso de ejecución, un script tampoco se ejecuta en Linux. */
	if (n < 2 || head[0] != '#' || head[1] != '!' || aurx_sys(SYS_faccessat, AT_FDCWD, path, X_OK)) return error;
	return run_script(head, path, argv, envp, loader, argc, depth);
}
