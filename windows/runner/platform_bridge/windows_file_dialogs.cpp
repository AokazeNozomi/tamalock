#include "windows_file_dialogs.h"

#pragma warning(push)
#pragma warning(disable : 4201)
#include <objbase.h>
#include <shobjidl.h>
#pragma warning(pop)

#include "windows_com_helpers.h"
#include "windows_path_guard.h"

namespace tamalock {
namespace {

std::optional<std::wstring> PickFolderWithTitle(HWND owner_hwnd,
                                                const wchar_t* title) {
  ComPtr<IFileOpenDialog> dialog;
  if (FAILED(::CoCreateInstance(CLSID_FileOpenDialog, nullptr,
                                CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(dialog.Put())))) {
    return std::nullopt;
  }

  DWORD options = 0;
  if (SUCCEEDED(dialog->GetOptions(&options))) {
    dialog->SetOptions(options | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM |
                       FOS_PATHMUSTEXIST | FOS_NOCHANGEDIR);
  }
  if (title != nullptr) {
    dialog->SetTitle(title);
  }

  if (FAILED(dialog->Show(owner_hwnd))) {
    return std::nullopt;
  }

  ComPtr<IShellItem> item;
  if (FAILED(dialog->GetResult(item.Put())) || !item) {
    return std::nullopt;
  }

  PWSTR raw_path = nullptr;
  if (FAILED(item->GetDisplayName(SIGDN_FILESYSPATH, &raw_path)) ||
      raw_path == nullptr) {
    return std::nullopt;
  }

  std::wstring result(raw_path);
  ::CoTaskMemFree(raw_path);
  return result;
}

std::optional<std::wstring> PickSaveFilePath(HWND owner_hwnd,
                                             const std::wstring& default_name) {
  ComPtr<IFileSaveDialog> dialog;
  if (FAILED(::CoCreateInstance(CLSID_FileSaveDialog, nullptr,
                                CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(dialog.Put())))) {
    return std::nullopt;
  }

  DWORD options = 0;
  if (SUCCEEDED(dialog->GetOptions(&options))) {
    dialog->SetOptions(options | FOS_OVERWRITEPROMPT | FOS_FORCEFILESYSTEM |
                       FOS_NOCHANGEDIR);
  }
  dialog->SetTitle(L"Save Decrypted Copy");

  const std::wstring sanitized =
      WindowsPathGuard::SanitizeExportFileName(default_name);
  dialog->SetFileName(sanitized.c_str());

  const COMDLG_FILTERSPEC all_files[] = {{L"All Files", L"*.*"}};
  dialog->SetFileTypes(1, all_files);

  if (FAILED(dialog->Show(owner_hwnd))) {
    return std::nullopt;
  }

  ComPtr<IShellItem> item;
  if (FAILED(dialog->GetResult(item.Put())) || !item) {
    return std::nullopt;
  }

  PWSTR raw_path = nullptr;
  if (FAILED(item->GetDisplayName(SIGDN_FILESYSPATH, &raw_path)) ||
      raw_path == nullptr) {
    return std::nullopt;
  }

  std::wstring result(raw_path);
  ::CoTaskMemFree(raw_path);
  return result;
}

}  // namespace

std::optional<std::wstring> WindowsFileDialogs::PickSyncedFolder(
    HWND owner_hwnd) {
  return PickFolderWithTitle(owner_hwnd, L"Select Synced Folder");
}

std::vector<std::wstring> WindowsFileDialogs::PickFiles(HWND owner_hwnd,
                                                        bool allow_multiple) {
  std::vector<std::wstring> paths;
  ComPtr<IFileOpenDialog> dialog;
  if (FAILED(::CoCreateInstance(CLSID_FileOpenDialog, nullptr,
                                CLSCTX_INPROC_SERVER,
                                IID_PPV_ARGS(dialog.Put())))) {
    return paths;
  }

  DWORD options = 0;
  if (SUCCEEDED(dialog->GetOptions(&options))) {
    options |= FOS_FORCEFILESYSTEM | FOS_FILEMUSTEXIST | FOS_NOCHANGEDIR;
    if (allow_multiple) {
      options |= FOS_ALLOWMULTISELECT;
    }
    dialog->SetOptions(options);
  }
  dialog->SetTitle(L"Import into Tamalock");

  const COMDLG_FILTERSPEC filters[] = {
      {L"All Files", L"*.*"},
      {L"Photos",
       L"*.jpg;*.jpeg;*.png;*.webp;*.gif;*.heic;*.bmp;*.tif;*.tiff;*.avif"},
      {L"Videos", L"*.mp4;*.m4v;*.mov;*.mkv;*.webm;*.avi;*.wmv;*.ts"},
      {L"Audio", L"*.mp3;*.m4a;*.aac;*.flac;*.wav;*.ogg;*.opus;*.wma"},
      {L"Comics & PDFs", L"*.cbz;*.cbr;*.cb7;*.cbt;*.pdf;*.epub"},
  };
  dialog->SetFileTypes(static_cast<UINT>(sizeof(filters) / sizeof(filters[0])),
                       filters);

  if (FAILED(dialog->Show(owner_hwnd))) {
    return paths;
  }

  ComPtr<IShellItemArray> items;
  if (FAILED(dialog->GetResults(items.Put())) || !items) {
    return paths;
  }

  DWORD count = 0;
  if (FAILED(items->GetCount(&count))) {
    return paths;
  }

  paths.reserve(static_cast<size_t>(count));
  for (DWORD i = 0; i < count; ++i) {
    ComPtr<IShellItem> item;
    if (FAILED(items->GetItemAt(i, item.Put())) || !item) {
      continue;
    }
    PWSTR raw_path = nullptr;
    if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &raw_path)) &&
        raw_path != nullptr) {
      paths.emplace_back(raw_path);
      ::CoTaskMemFree(raw_path);
    }
  }
  return paths;
}

std::optional<std::wstring> WindowsFileDialogs::PickBundle(HWND owner_hwnd) {
  return PickFolderWithTitle(owner_hwnd, L"Select Tamalock Bundle (.tamalock)");
}

std::optional<std::wstring> WindowsFileDialogs::PickExportBundleDestination(
    HWND owner_hwnd,
    const std::wstring& source_path,
    const std::vector<std::wstring>& authorized_roots) {
  std::wstring canon_source;
  if (!WindowsBundleTransfer::ValidateAuthorizedBundleSource(
          source_path, authorized_roots, &canon_source)) {
    return std::nullopt;
  }
  return PickFolderWithTitle(owner_hwnd, L"Export Tamalock Bundle");
}

bool WindowsFileDialogs::ExportBundleToDestination(
    const std::wstring& source_path,
    const std::wstring& dest_root,
    const std::wstring& suggested_name,
    const std::vector<std::wstring>& authorized_roots,
    const std::atomic<bool>* alive) {
  return WindowsBundleTransfer::ExportBundleToDestination(
      source_path, dest_root, suggested_name, authorized_roots, alive);
}

std::optional<ShareDestination>
WindowsFileDialogs::PickShareDestinationForMemoryFiles(
    HWND owner_hwnd,
    const std::vector<MemoryFileToSave>& files) {
  if (files.empty()) {
    return std::nullopt;
  }
  if (files.size() == 1) {
    const std::optional<std::wstring> save_path =
        PickSaveFilePath(owner_hwnd, files[0].name);
    if (!save_path.has_value() || save_path->empty()) {
      return std::nullopt;
    }
    ShareDestination dest;
    dest.is_single_file = true;
    dest.path = *save_path;
    return dest;
  }

  const std::optional<std::wstring> folder =
      PickFolderWithTitle(owner_hwnd, L"Save Decrypted Copies");
  if (!folder.has_value() || folder->empty()) {
    return std::nullopt;
  }
  ShareDestination dest;
  dest.is_single_file = false;
  dest.path = *folder;
  return dest;
}

bool WindowsFileDialogs::WriteDecryptedFilesToDestination(
    const ShareDestination& destination,
    const std::vector<MemoryFileToSave>& files,
    const std::atomic<bool>* alive) {
  return WindowsBundleTransfer::WriteDecryptedFilesToDestination(
      destination, files, alive);
}

std::optional<ShareDestination> WindowsFileDialogs::PickShareDestinationForPaths(
    HWND owner_hwnd,
    const std::vector<std::wstring>& paths,
    const std::wstring& cleanup_dir_path) {
  std::vector<std::wstring> validated_files;
  if (!WindowsPathGuard::ValidateAllStagedFilesInCleanupDir(
          paths, cleanup_dir_path, &validated_files, nullptr) ||
      validated_files.empty()) {
    return std::nullopt;
  }
  if (validated_files.size() == 1) {
    const std::optional<std::wstring> save_path =
        PickSaveFilePath(owner_hwnd, WindowsPathGuard::BaseName(validated_files[0]));
    if (!save_path.has_value() || save_path->empty()) {
      return std::nullopt;
    }
    ShareDestination dest;
    dest.is_single_file = true;
    dest.path = *save_path;
    return dest;
  }

  const std::optional<std::wstring> folder =
      PickFolderWithTitle(owner_hwnd, L"Save Decrypted Copies");
  if (!folder.has_value() || folder->empty()) {
    return std::nullopt;
  }
  ShareDestination dest;
  dest.is_single_file = false;
  dest.path = *folder;
  return dest;
}

bool WindowsFileDialogs::CopyStagedFilesToDestination(
    const ShareDestination& destination,
    const std::vector<std::wstring>& paths,
    const std::wstring& cleanup_dir_path,
    const std::atomic<bool>* alive) {
  return WindowsBundleTransfer::CopyStagedFilesToDestination(
      destination, paths, cleanup_dir_path, alive);
}

void WindowsFileDialogs::CleanupShareTempDir(
    const std::wstring& cleanup_dir_path) {
  WindowsPathGuard::CleanupShareTempDir(cleanup_dir_path);
}

bool WindowsFileDialogs::DeleteDirectoryRecursive(
    const std::wstring& dir_path) {
  return WindowsPathGuard::DeleteDirectoryRecursive(dir_path);
}

void WindowsFileDialogs::SweepStaleShareTempDirs(bool include_drag_dirs) {
  WindowsPathGuard::SweepStaleShareTempDirs(include_drag_dirs);
}

std::wstring WindowsFileDialogs::SanitizeExportFileName(
    const std::wstring& raw_name) {
  return WindowsPathGuard::SanitizeExportFileName(raw_name);
}

std::wstring WindowsFileDialogs::DeduplicateExportFileName(
    const std::wstring& sanitized,
    std::set<std::wstring>* used_lower) {
  return WindowsPathGuard::DeduplicateExportFileName(sanitized, used_lower);
}

std::wstring WindowsFileDialogs::CreatePrivateDragStagingDir() {
  return WindowsPathGuard::CreatePrivateDragStagingDir();
}

std::wstring WindowsFileDialogs::CreatePrivateImportStagingDir() {
  return WindowsPathGuard::CreatePrivateImportStagingDir();
}

void WindowsFileDialogs::CleanupDragTempDir(const std::wstring& dir_path) {
  WindowsPathGuard::CleanupDragTempDir(dir_path);
}

}  // namespace tamalock
