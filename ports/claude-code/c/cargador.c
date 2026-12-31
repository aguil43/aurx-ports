/* Abre un programa de Linux arm64 enlazado con musl, como hace el kernel con los suyos.
 *
 *   cargador [--argv0 NOMBRE] PROGRAMA [ARGUMENTOS...]
 *
 * Android no deja ejecutar archivos de la carpeta personal, pero sí mapearlos: es lo que hace linker64. Aquí se
 * mapean el programa, sin modificarlo, y la musl que está junto al cargador, y se salta a ella con la pila que
 * espera recibir un proceso recién creado. */
#define _GNU_SOURCE
#include <elf.h>
#include <errno.h>
#include <fcntl.h>
#include <limits.h>
#include <signal.h>
#include <stdarg.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/auxv.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#ifndef MAP_FIXED_NOREPLACE
#define MAP_FIXED_NOREPLACE 0x100000
#endif

extern char **environ;

static _Noreturn void die(const char *format, ...)
{
    va_list args;
    va_start(args, format);
    fputs("cargador: ", stderr);
    vfprintf(stderr, format, args);
    fputc('\n', stderr);
    va_end(args);
    exit(126);
}

struct image {
    uintptr_t base, entry, phdr;
    size_t phnum;
};

static void load(const char *path, int type, struct image *image)
{
    const uintptr_t page = (uintptr_t)getpagesize();
    int fd = open(path, O_RDONLY | O_CLOEXEC);
    if (fd < 0)
        die("%s: %s", path, strerror(errno));
    Elf64_Ehdr header;
    Elf64_Phdr phdrs[64];
    if (pread(fd, &header, sizeof header, 0) != sizeof header || memcmp(header.e_ident, ELFMAG, SELFMAG) != 0
        || header.e_ident[EI_CLASS] != ELFCLASS64 || header.e_machine != EM_AARCH64 || header.e_type != type
        || header.e_phentsize != sizeof *phdrs || header.e_phnum == 0 || header.e_phnum > 64)
        die("%s no es un programa que sepa abrir", path);
    const size_t size = header.e_phnum * sizeof *phdrs;
    if (pread(fd, phdrs, size, (off_t)header.e_phoff) != (ssize_t)size)
        die("%s está incompleto", path);

    struct stat info;
    if (fstat(fd, &info) != 0)
        die("%s: %s", path, strerror(errno));
    uintptr_t low = UINTPTR_MAX, high = 0;
    for (int i = 0; i < header.e_phnum; i++) {
        if (phdrs[i].p_type != PT_LOAD)
            continue;
        if (phdrs[i].p_offset + phdrs[i].p_filesz > (uint64_t)info.st_size || phdrs[i].p_filesz > phdrs[i].p_memsz)
            die("%s está incompleto", path);
        if (phdrs[i].p_vaddr < low)
            low = phdrs[i].p_vaddr & -page;
        if (phdrs[i].p_vaddr + phdrs[i].p_memsz > high)
            high = phdrs[i].p_vaddr + phdrs[i].p_memsz;
    }
    if (low >= high)
        die("%s no tiene nada que abrir", path);

    /* Se reserva todo el espacio de una vez y los segmentos van encima. */
    void *wanted = type == ET_EXEC ? (void *)low : NULL;
    void *space = mmap(wanted, high - low, PROT_NONE,
                       MAP_PRIVATE | MAP_ANONYMOUS | MAP_NORESERVE | (wanted ? MAP_FIXED_NOREPLACE : 0), -1, 0);
    if (space == MAP_FAILED || (wanted && space != wanted))
        die("no hay sitio en memoria para %s", path);
    const uintptr_t bias = (uintptr_t)space - low;

    image->phdr = 0;
    for (int i = 0; i < header.e_phnum; i++) {
        const Elf64_Phdr *p = &phdrs[i];
        if (p->p_type != PT_LOAD)
            continue;
        const int prot = (p->p_flags & PF_R ? PROT_READ : 0) | (p->p_flags & PF_W ? PROT_WRITE : 0)
                         | (p->p_flags & PF_X ? PROT_EXEC : 0);
        const uintptr_t start = bias + p->p_vaddr, shift = start & (page - 1);
        const uintptr_t file_end = start + p->p_filesz, end = start + p->p_memsz;
        uintptr_t mapped = start - shift;
        if (p->p_filesz > 0) {
            if (mmap((void *)mapped, p->p_filesz + shift, prot, MAP_PRIVATE | MAP_FIXED, fd,
                     (off_t)(p->p_offset - shift)) == MAP_FAILED)
                die("%s: %s", path, strerror(errno));
            mapped = (file_end + page - 1) & -page;
            if (end > file_end && (prot & PROT_WRITE))
                memset((void *)file_end, 0, (end < mapped ? end : mapped) - file_end);
        }
        if (end > mapped
            && mmap((void *)mapped, end - mapped, prot, MAP_PRIVATE | MAP_ANONYMOUS | MAP_FIXED, -1, 0) == MAP_FAILED)
            die("%s: %s", path, strerror(errno));
        if (header.e_phoff >= p->p_offset && header.e_phoff + size <= p->p_offset + p->p_filesz)
            image->phdr = start + (header.e_phoff - p->p_offset);
    }
    close(fd);
    if (image->phdr == 0)
        die("%s no lleva sus cabeceras", path);
    image->base = bias;
    image->entry = bias + header.e_entry;
    image->phnum = header.e_phnum;
}

int main(int argc, char **argv)
{
    static char self[PATH_MAX], program[PATH_MAX], libc[PATH_MAX + 32];
    if (!realpath(argv[0], self))
        die("%s: %s", argv[0], strerror(errno));
    int first = 1;
    char *name = NULL;
    if (argc > 3 && strcmp(argv[1], "--argv0") == 0) {
        name = argv[2];
        first = 3;
    }
    if (argc <= first) {
        fputs("Uso: cargador [--argv0 NOMBRE] PROGRAMA [ARGUMENTOS...]\n", stderr);
        return 2;
    }
    if (!realpath(argv[first], program))
        die("%s: %s", argv[first], strerror(errno));
    argv[first] = name ? name : argv[first];
    argv += first;
    argc -= first;
    snprintf(libc, sizeof libc, "%.*s/ld-musl-aarch64.so.1", (int)(strrchr(self, '/') - self), self);
    /* La musl lo usa para abrir otra vez el programa cuando se lanza a sí mismo. */
    if (setenv("AURX_CARGADOR", self, 1) != 0)
        die("%s", strerror(errno));

    struct image main_image, libc_image;
    load(program, ET_EXEC, &main_image);
    load(libc, ET_DYN, &libc_image);

    /* Los avisos de fallos de Android no entienden un programa con otra libc. */
    struct sigaction action = { .sa_handler = SIG_DFL };
    for (int i = 1; i < 65; i++) {
        struct sigaction old;
        if (sigaction(i, NULL, &old) == 0 && old.sa_handler != SIG_IGN && old.sa_handler != SIG_DFL)
            sigaction(i, &action, NULL);
    }

    Elf64_auxv_t aux[64];
    size_t aux_count = 0;
    int fd = open("/proc/self/auxv", O_RDONLY | O_CLOEXEC);
    if (fd >= 0) {
        ssize_t got = read(fd, aux, sizeof aux - 8 * sizeof *aux);
        close(fd);
        aux_count = got > 0 ? (size_t)got / sizeof *aux : 0;
    }
    while (aux_count > 0 && aux[aux_count - 1].a_type == AT_NULL)
        aux_count--;
    if (aux_count == 0)
        die("no puedo leer /proc/self/auxv");
    const uint64_t changes[][2] = {
        { AT_PHDR, main_image.phdr },   { AT_PHENT, sizeof(Elf64_Phdr) }, { AT_PHNUM, main_image.phnum },
        { AT_ENTRY, main_image.entry }, { AT_BASE, libc_image.base },     { AT_EXECFN, (uint64_t)program },
    };
    for (size_t i = 0; i < sizeof changes / sizeof *changes; i++) {
        size_t j = 0;
        while (j < aux_count && aux[j].a_type != changes[i][0])
            j++;
        if (j == aux_count)
            aux_count++;
        aux[j].a_type = changes[i][0];
        aux[j].a_un.a_val = changes[i][1];
    }
    aux[aux_count++] = (Elf64_auxv_t){ .a_type = AT_NULL };

    size_t env_count = 0;
    while (environ[env_count])
        env_count++;
    /* argc, argv, NULL, envp, NULL y auxv, alineado a 16. */
    const size_t words = 1 + (size_t)argc + 1 + env_count + 1 + aux_count * 2;
    uintptr_t *stack = __builtin_alloca_with_align((words + 2) * sizeof *stack, 128);
    size_t n = 0;
    stack[n++] = (uintptr_t)argc;
    for (int i = 0; i < argc; i++)
        stack[n++] = (uintptr_t)argv[i];
    stack[n++] = 0;
    for (size_t i = 0; i < env_count; i++)
        stack[n++] = (uintptr_t)environ[i];
    stack[n++] = 0;
    memcpy(&stack[n], aux, aux_count * sizeof *aux);

    fflush(NULL);
    __asm__ volatile("mov sp, %0\n"
                     "mov x29, xzr\n"
                     "mov x30, xzr\n"
                     "mov x0, xzr\n"
                     "br %1\n"
                     :
                     : "r"(stack), "r"(libc_image.entry)
                     : "x0", "memory");
    __builtin_unreachable();
}
