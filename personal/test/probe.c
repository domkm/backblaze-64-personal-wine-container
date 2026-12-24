/* Report how Wine presents a drive and a folder on it, then copy the folder's
 * contents through Wine's own file calls.
 * probe.exe <drive, "D:\"> <folder, "D:\name"> <output folder> */
#define _WIN32_WINNT 0x0A00
#include <windows.h>
#include <stdio.h>
#include <wchar.h>

static int files, folders, failed, longest, plain_long, plain_long_failed;

static const char *drive_type(UINT type)
{
    static const char *names[] = {"unknown", "no root", "removable", "fixed", "network", "cdrom", "ramdisk"};
    return type < 7 ? names[type] : "?";
}

static void device_info(const wchar_t *label, const wchar_t *path)
{
    void *io[2];
    struct { ULONG DeviceType, Characteristics; } info = {0};
    LONG (WINAPI *query)(HANDLE, void *, void *, ULONG, int) =
        (void *)GetProcAddress(GetModuleHandleW(L"ntdll"), "NtQueryVolumeInformationFile");
    FILE_ATTRIBUTE_TAG_INFO tag = {0};
    BYTE remote[1024];
    HANDLE h = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING,
                           FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, NULL);

    if (h == INVALID_HANDLE_VALUE) { printf("%ls: open failed %lu\n", label, GetLastError()); failed++; return; }
    query(h, io, &info, sizeof(info), 4 /* FileFsDeviceInformation */);
    GetFileInformationByHandleEx(h, FileAttributeTagInfo, &tag, sizeof(tag));
    printf("%ls: device type %#lx (0x8 disk, 0x14 network), remote %s, attributes %#lx, reparse point %s, tag %#lx, remote protocol %s\n",
           label, (unsigned long)info.DeviceType, info.Characteristics & 0x10 ? "yes" : "no", tag.FileAttributes,
           tag.FileAttributes & FILE_ATTRIBUTE_REPARSE_POINT ? "yes" : "no", tag.ReparseTag,
           GetFileInformationByHandleEx(h, FileRemoteProtocolInfo, remote, sizeof(remote)) ? "yes" : "no");
    CloseHandle(h);
}

static void copy(const wchar_t *from, const wchar_t *to)
{
    static int shown;
    wchar_t *a = malloc(32768 * sizeof(*a)), *b = malloc(32768 * sizeof(*b));
    WIN32_FIND_DATAW d;
    HANDLE h;

    CreateDirectoryW(to, NULL);
    swprintf(a, 32768, L"%ls\\*", from);
    h = FindFirstFileW(a, &d);
    if (h == INVALID_HANDLE_VALUE) { printf("list failed %lu: %ls\n", GetLastError(), from); failed++; goto done; }
    do
    {
        if (!wcscmp(d.cFileName, L".") || !wcscmp(d.cFileName, L"..")) continue;
        swprintf(a, 32768, L"%ls\\%ls", from, d.cFileName);
        swprintf(b, 32768, L"%ls\\%ls", to, d.cFileName);
        if (d.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) { folders++; copy(a, b); continue; }
        files++;
        if (!shown)
        {
            shown = 1;
            device_info(L"file in folder", a);
        }
        if (!CopyFileW(a, b, TRUE)) { printf("copy failed %lu: %ls\n", GetLastError(), a); failed++; }
        if ((int)wcslen(a) - 4 > longest) longest = wcslen(a) - 4;
        if (wcslen(a) - 4 > 259) /* the same path without the \\?\ prefix */
        {
            HANDLE f = CreateFileW(a + 4, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, 0, NULL);
            plain_long++;
            if (f == INVALID_HANDLE_VALUE) plain_long_failed++; else CloseHandle(f);
        }
    } while (FindNextFileW(h, &d));
    FindClose(h);
done:
    free(a);
    free(b);
}

int wmain(int argc, wchar_t **argv)
{
    wchar_t fs[64] = L"", volume[MAX_PATH] = L"", from[1024], to[1024];
    WIN32_FIND_DATAW d;
    HANDLE h;
    DWORD serial = 0;

    if (argc != 4) return 2;
    GetVolumeInformationW(argv[1], NULL, 0, &serial, NULL, NULL, fs, 64);
    printf("drive %ls: %s, file system %ls, serial %s\n", argv[1], drive_type(GetDriveTypeW(argv[1])), fs, serial ? "set" : "none");
    swprintf(from, 1024, L"%ls\\", argv[2]);
    printf("folder %ls: drive type of the folder %s\n", argv[2], drive_type(GetDriveTypeW(from)));
    if (GetVolumePathNameW(argv[2], volume, MAX_PATH)) printf("folder is on volume %ls\n", volume);
    if ((h = FindFirstFileW(argv[2], &d)) != INVALID_HANDLE_VALUE)
    {
        printf("folder as listed by its drive: attributes %#lx, reparse point %s\n", d.dwFileAttributes,
               d.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT ? "yes" : "no");
        if (d.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT) failed++;
        FindClose(h);
    }
    else failed++;
    device_info(L"drive root", argv[1]);
    device_info(L"folder", argv[2]);

    swprintf(from, 1024, L"%ls\\new.txt", argv[2]);
    h = CreateFileW(from, GENERIC_WRITE, 0, NULL, CREATE_NEW, 0, NULL);
    printf("write into folder: %s\n", h == INVALID_HANDLE_VALUE ? "refused" : "ALLOWED");
    if (h != INVALID_HANDLE_VALUE) { CloseHandle(h); failed++; }

    swprintf(from, 1024, L"%ls.bzvol", argv[1]);
    swprintf(to, 1024, L"%ls.bzvol\\probe.txt", argv[1]);
    CreateDirectoryW(from, NULL);
    h = CreateFileW(to, GENERIC_WRITE, 0, NULL, CREATE_NEW, 0, NULL);
    printf("write into .bzvol: %s\n", h == INVALID_HANDLE_VALUE ? "REFUSED" : "allowed");
    if (h == INVALID_HANDLE_VALUE) failed++; else { CloseHandle(h); DeleteFileW(to); }

    swprintf(from, 1024, L"\\\\?\\%ls", argv[2]);
    swprintf(to, 1024, L"\\\\?\\%ls", argv[3]);
    copy(from, to);
    printf("copied %d files in %d folders, longest path %d, failures %d\n", files, folders, longest, failed);
    printf("paths over 259 characters: %d, of which %d cannot be opened without the \\\\?\\ prefix\n", plain_long, plain_long_failed);
    return failed ? 1 : 0;
}
