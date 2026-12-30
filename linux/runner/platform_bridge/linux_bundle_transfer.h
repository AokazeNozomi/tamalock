#ifndef TAMALOCK_LINUX_BUNDLE_TRANSFER_H_
#define TAMALOCK_LINUX_BUNDLE_TRANSFER_H_

#include <cstdint>
#include <string>
#include <vector>

namespace tamalock {

// Pure filesystem helper for validating and atomically exporting `.tamalock`
// bundles without following symlinks or allowing self-overwrite/self-nesting.
class LinuxBundleTransfer {
 public:
  static constexpr uint64_t kMaxManifestBytes = 2ULL * 1024ULL * 1024ULL;

  LinuxBundleTransfer() = delete;

  // Verifies |raw_source| is a non-symlink `*.tamalock` directory directly
  // inside one of |authorized_roots| containing a regular non-symlink
  // `manifest.tml` <= kMaxManifestBytes. Returns the canonical path or "".
  static std::string ValidateAuthorizedBundleSource(
      const std::string& raw_source,
      const std::vector<std::string>& authorized_roots);

  // TOCTOU-free dir-fd-anchored copy of `manifest.tml` (<= kMaxManifestBytes)
  // plus regular non-symlink files inside `{items, thumbs, subs, meta}`.
  static bool CopyBundleAllowlisted(const std::string& src_dir,
                                    const std::string& dst_dir);

  // Stages and atomically moves an authorized `.tamalock` bundle copy to
  // `<dest_folder>/<suggested_name>.tamalock`. Safe for worker threads.
  static bool ExportBundleToDestination(
      const std::string& source_path,
      const std::string& suggested_name,
      const std::vector<std::string>& authorized_roots,
      const std::string& dest_folder);
};

}  // namespace tamalock

#endif  // TAMALOCK_LINUX_BUNDLE_TRANSFER_H_
