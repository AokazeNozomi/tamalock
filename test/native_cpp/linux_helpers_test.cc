#include <fcntl.h>
#include <glib-object.h>
#include <glib.h>
#include <sys/stat.h>
#include <unistd.h>

#include <atomic>
#include <cassert>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <memory>
#include <set>
#include <string>
#include <vector>

#include "platform_bridge/linux_bundle_transfer.h"
#include "platform_bridge/linux_main_loop_dispatch.h"
#include "platform_bridge/linux_path_guard.h"
#include "platform_bridge/linux_secret_store.h"

namespace {

std::string g_stub_tmp_dir;
std::atomic<uint64_t> g_prng_counter{1};

struct QueuedMainLoopTask {
  GSourceFunc fn = nullptr;
  gpointer data = nullptr;
  GDestroyNotify notify = nullptr;
};

std::vector<QueuedMainLoopTask> g_queued_tasks;
int g_unref_count = 0;

void PumpMainLoopTasks(bool invoke_fn) {
  auto batch = std::move(g_queued_tasks);
  g_queued_tasks.clear();
  for (auto& task : batch) {
    if (invoke_fn && task.fn != nullptr) {
      task.fn(task.data);
    }
    if (task.notify != nullptr) {
      task.notify(task.data);
    }
  }
}

void WriteTextFile(const std::string& path, const std::string& content) {
  const int fd =
      open(path.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, 0600);
  assert(fd >= 0);
  size_t off = 0;
  while (off < content.size()) {
    const ssize_t n = write(fd, content.data() + off, content.size() - off);
    assert(n > 0);
    off += static_cast<size_t>(n);
  }
  assert(close(fd) == 0);
}

std::string ReadTextFile(const std::string& path) {
  std::ifstream in(path, std::ios::binary);
  assert(in.is_open());
  return std::string((std::istreambuf_iterator<char>(in)),
                     std::istreambuf_iterator<char>());
}

bool PathExistsNoFollow(const std::string& path) {
  struct stat st {};
  return lstat(path.c_str(), &st) == 0;
}

std::string MakeTempRoot() {
  char tmpl[] = "/tmp/tamalock_cpp_test_XXXXXX";
  char* created = mkdtemp(tmpl);
  assert(created != nullptr);
  return std::string(created);
}

void TestSanitizeExtension() {
  using tamalock::LinuxPathGuard;
  assert(LinuxPathGuard::SanitizeExtension(".PNG") == "png");
  assert(LinuxPathGuard::SanitizeExtension("jpg2") == "jpg2");
  assert(LinuxPathGuard::SanitizeExtension("HeIc") == "heic");
  assert(LinuxPathGuard::SanitizeExtension("") == "");
  assert(LinuxPathGuard::SanitizeExtension(".") == "");
  assert(LinuxPathGuard::SanitizeExtension("..png") == "");
  assert(LinuxPathGuard::SanitizeExtension("a.b") == "");
  assert(LinuxPathGuard::SanitizeExtension("a/b") == "");
  assert(LinuxPathGuard::SanitizeExtension("a\\b") == "");
  assert(LinuxPathGuard::SanitizeExtension("a\xE9" "b") == "");
  assert(LinuxPathGuard::SanitizeExtension("\xE9") == "");
  // Header contract: capped at 16 lowercase ASCII alphanumeric chars.
  const std::string truncated =
      LinuxPathGuard::SanitizeExtension(".ABCDEFGHIJKLMNOPQRST");
  assert(truncated == "abcdefghijklmnop");
  assert(truncated.size() == 16);
}

void TestSanitizeAndDeduplicateExportName() {
  using tamalock::LinuxPathGuard;
  assert(LinuxPathGuard::SanitizeExportName("dir/my:file*name?.png", "item") ==
         "my_file_name_.png");
  assert(LinuxPathGuard::SanitizeExportName("  ..hidden.. ", "fallback") ==
         "hidden");
  assert(LinuxPathGuard::SanitizeExportName(".", "fallback") == "fallback");
  assert(LinuxPathGuard::SanitizeExportName("..", "fallback") == "fallback");
  assert(LinuxPathGuard::SanitizeExportName("", "fallback") == "fallback");
  assert(LinuxPathGuard::SanitizeExportName("a\x01\x7f" "b", "item") == "a__b");

  // UTF-8 multi-byte boundary safety and 180-byte ceiling.
  std::string multibyte;
  for (int i = 0; i < 65; ++i) {
    multibyte += "\xC3\xA9";  // 2-byte UTF-8 'é' (130 bytes total)
  }
  multibyte += multibyte;  // 260 bytes
  multibyte += ".png";
  const std::string sanitized =
      LinuxPathGuard::SanitizeExportName(multibyte, "fallback");
  assert(sanitized.size() <= 180);
  assert(sanitized.size() >= 4 &&
         sanitized.substr(sanitized.size() - 4) == ".png");
  // Ensure no trailing incomplete UTF-8 lead byte before ".png".
  const std::string stem = sanitized.substr(0, sanitized.size() - 4);
  assert(!stem.empty());
  assert((static_cast<unsigned char>(stem.back()) & 0xC0U) != 0xC0U);

  std::set<std::string> used;
  assert(LinuxPathGuard::DeduplicateExportName("Photo.png", &used) ==
         "Photo.png");
  assert(LinuxPathGuard::DeduplicateExportName("photo.png", &used) ==
         "photo (2).png");
  assert(LinuxPathGuard::DeduplicateExportName("PHOTO.PNG", &used) ==
         "PHOTO (3).PNG");
}

void TestStagingAndNoFollowFileOps(const std::string& root) {
  using tamalock::LinuxPathGuard;

  const std::string outside_file = root + "/outside_secret.txt";
  WriteTextFile(outside_file, "keep-me");

  const std::string stage_dir = LinuxPathGuard::CreatePrivateImportStagingDir();
  assert(!stage_dir.empty());
  assert(LinuxPathGuard::HasPrefix(LinuxPathGuard::BasenameOf(stage_dir),
                                   "tamalock_stage_"));
  struct stat st {};
  assert(lstat(stage_dir.c_str(), &st) == 0);
  assert(S_ISDIR(st.st_mode));
  assert(!S_ISLNK(st.st_mode));
  assert((st.st_mode & 0777) == 0700);

  const std::string staged_file =
      LinuxPathGuard::CreateOpaqueStagingFilePath(stage_dir, ".PNG");
  assert(!staged_file.empty());
  assert(LinuxPathGuard::ParentDirOf(staged_file) == stage_dir);
  const std::string leaf = LinuxPathGuard::BasenameOf(staged_file);
  assert(leaf.size() == 32 + 4);
  assert(leaf.substr(32) == ".png");

  const uint8_t payload[] = {0xDE, 0xAD, 0xBE, 0xEF};
  assert(LinuxPathGuard::WriteFileStrictNewNoFollow(staged_file, payload,
                                                    sizeof(payload)));
  // Reject existing target (O_EXCL).
  assert(!LinuxPathGuard::WriteFileStrictNewNoFollow(staged_file, payload,
                                                     sizeof(payload)));

  // Reject symlink target (O_NOFOLLOW).
  const std::string symlink_target = stage_dir + "/link_out.bin";
  assert(symlink(outside_file.c_str(), symlink_target.c_str()) == 0);
  assert(!LinuxPathGuard::WriteFileStrictNewNoFollow(symlink_target, payload,
                                                     sizeof(payload)));
  assert(ReadTextFile(outside_file) == "keep-me");

  // Reject creating opaque path inside a symlink directory.
  const std::string dir_link = root + "/dir_link";
  assert(symlink(stage_dir.c_str(), dir_link.c_str()) == 0);
  assert(LinuxPathGuard::CreateOpaqueStagingFilePath(dir_link, "png").empty());
  assert(unlink(dir_link.c_str()) == 0);

  // Nested dir + symlink to outside file must NOT delete outside file.
  const std::string nested = stage_dir + "/nested";
  assert(mkdir(nested.c_str(), 0700) == 0);
  const std::string nested_link = nested + "/escape";
  assert(symlink(outside_file.c_str(), nested_link.c_str()) == 0);
  LinuxPathGuard::RecursiveDeleteNoFollow(stage_dir);
  assert(!PathExistsNoFollow(stage_dir));
  assert(PathExistsNoFollow(outside_file));
  assert(ReadTextFile(outside_file) == "keep-me");
}

void TestShareCleanupAndDirectChild(const std::string& root) {
  using tamalock::LinuxPathGuard;

  const std::string share_dir = g_stub_tmp_dir + "/tamalock_share_abc123";
  assert(mkdir(share_dir.c_str(), 0700) == 0);
  assert(!LinuxPathGuard::ValidateShareCleanupDir(share_dir).empty());

  const std::string wrong_prefix = g_stub_tmp_dir + "/other_dir_abc123";
  assert(mkdir(wrong_prefix.c_str(), 0700) == 0);
  assert(LinuxPathGuard::ValidateShareCleanupDir(wrong_prefix).empty());

  const std::string share_symlink = g_stub_tmp_dir + "/tamalock_share_link";
  assert(symlink(share_dir.c_str(), share_symlink.c_str()) == 0);
  assert(LinuxPathGuard::ValidateShareCleanupDir(share_symlink).empty());

  const std::string outside_share = root + "/tamalock_share_outside";
  assert(mkdir(outside_share.c_str(), 0700) == 0);
  assert(LinuxPathGuard::ValidateShareCleanupDir(outside_share).empty());

  const std::string child = share_dir + "/file.bin";
  WriteTextFile(child, "ok");
  assert(LinuxPathGuard::IsDirectChildNonSymlink(share_dir, child));

  const std::string child_link = share_dir + "/link.bin";
  assert(symlink(child.c_str(), child_link.c_str()) == 0);
  assert(!LinuxPathGuard::IsDirectChildNonSymlink(share_dir, child_link));

  const std::string sub = share_dir + "/sub";
  assert(mkdir(sub.c_str(), 0700) == 0);
  const std::string grandchild = sub + "/deep.bin";
  WriteTextFile(grandchild, "deep");
  assert(!LinuxPathGuard::IsDirectChildNonSymlink(share_dir, grandchild));
  assert(!LinuxPathGuard::IsDirectChildNonSymlink(share_dir, share_dir + "/.."));
  assert(!LinuxPathGuard::IsDirectChildNonSymlink(share_dir,
                                                  share_dir + "/missing.bin"));
}

void TestBundleTransfer(const std::string& root) {
  using tamalock::LinuxBundleTransfer;

  const std::string auth_root = root + "/auth";
  const std::string unauth_root = root + "/unauth";
  const std::string dest_root = root + "/dest";
  assert(mkdir(auth_root.c_str(), 0700) == 0);
  assert(mkdir(unauth_root.c_str(), 0700) == 0);
  assert(mkdir(dest_root.c_str(), 0700) == 0);

  const std::string bundle = auth_root + "/vault.tamalock";
  assert(mkdir(bundle.c_str(), 0700) == 0);
  WriteTextFile(bundle + "/manifest.tml", "MANIFEST");
  assert(mkdir((bundle + "/items").c_str(), 0700) == 0);
  WriteTextFile(bundle + "/items/a.enc", "ENC_A");
  assert(mkdir((bundle + "/thumbs").c_str(), 0700) == 0);
  WriteTextFile(bundle + "/thumbs/t.enc", "THUMB");
  assert(mkdir((bundle + "/extra").c_str(), 0700) == 0);
  WriteTextFile(bundle + "/extra/secret.txt", "NOPE");

  const std::string outside_secret = root + "/outside_bundle_secret.txt";
  WriteTextFile(outside_secret, "SECRET");
  assert(symlink(outside_secret.c_str(),
                 (bundle + "/items/symlink.enc").c_str()) == 0);

  const std::vector<std::string> roots{auth_root};
  assert(!LinuxBundleTransfer::ValidateAuthorizedBundleSource(bundle, roots)
              .empty());
  assert(LinuxBundleTransfer::ValidateAuthorizedBundleSource(bundle, {})
             .empty());

  // Unauthorized root rejected.
  const std::string unauth_bundle = unauth_root + "/other.tamalock";
  assert(mkdir(unauth_bundle.c_str(), 0700) == 0);
  WriteTextFile(unauth_bundle + "/manifest.tml", "M");
  assert(LinuxBundleTransfer::ValidateAuthorizedBundleSource(unauth_bundle,
                                                             roots)
             .empty());

  // Symlink bundle directory rejected.
  const std::string symlink_bundle = auth_root + "/link.tamalock";
  assert(symlink(unauth_bundle.c_str(), symlink_bundle.c_str()) == 0);
  assert(LinuxBundleTransfer::ValidateAuthorizedBundleSource(symlink_bundle,
                                                             roots)
             .empty());

  // Symlink manifest.tml rejected.
  const std::string bad_man_bundle = auth_root + "/badman.tamalock";
  assert(mkdir(bad_man_bundle.c_str(), 0700) == 0);
  assert(symlink(outside_secret.c_str(),
                 (bad_man_bundle + "/manifest.tml").c_str()) == 0);
  assert(LinuxBundleTransfer::ValidateAuthorizedBundleSource(bad_man_bundle,
                                                             roots)
             .empty());

  // Allowlisted export succeeds, copies only allowed regular files.
  assert(LinuxBundleTransfer::ExportBundleToDestination(bundle, "Exported",
                                                        roots, dest_root));
  const std::string exported = dest_root + "/Exported.tamalock";
  assert(ReadTextFile(exported + "/manifest.tml") == "MANIFEST");
  assert(ReadTextFile(exported + "/items/a.enc") == "ENC_A");
  assert(ReadTextFile(exported + "/thumbs/t.enc") == "THUMB");
  assert(!PathExistsNoFollow(exported + "/items/symlink.enc"));
  assert(!PathExistsNoFollow(exported + "/extra"));

  // Self-overwrite and self-nesting rejected.
  assert(!LinuxBundleTransfer::ExportBundleToDestination(bundle, "vault", roots,
                                                         auth_root));
  assert(!LinuxBundleTransfer::ExportBundleToDestination(bundle, "nested",
                                                         roots, bundle));

  // Export from unauthorized root rejected.
  assert(!LinuxBundleTransfer::ExportBundleToDestination(
      unauth_bundle, "bad", roots, dest_root));
}

void TestMainLoopDispatch() {
  using tamalock::LinuxMainLoopDispatch;

  struct TrackedGuard {
    int* destroyed = nullptr;
    TrackedGuard(int* d) : destroyed(d) {}
    TrackedGuard(const TrackedGuard&) = delete;
    TrackedGuard& operator=(const TrackedGuard&) = delete;
    TrackedGuard(TrackedGuard&& other) noexcept : destroyed(other.destroyed) {
      other.destroyed = nullptr;
    }
    ~TrackedGuard() {
      if (destroyed != nullptr) {
        ++(*destroyed);
      }
    }
  };

  // Post runs move-only callable and destroys captured guard.
  int post_ran = 0;
  int post_destroyed = 0;
  LinuxMainLoopDispatch::Post(
      [&post_ran, guard = TrackedGuard(&post_destroyed)]() { ++post_ran; });
  assert(post_ran == 0);
  assert(post_destroyed == 0);
  PumpMainLoopTasks(/*invoke_fn=*/true);
  assert(post_ran == 1);
  assert(post_destroyed == 1);

  // PostIfAlive runs when alive and destroys captured guard.
  auto alive = std::make_shared<std::atomic<bool>>(true);
  int alive_ran = 0;
  int alive_destroyed = 0;
  LinuxMainLoopDispatch::PostIfAlive(
      alive, [&alive_ran, guard = TrackedGuard(&alive_destroyed)]() {
        ++alive_ran;
      });
  PumpMainLoopTasks(/*invoke_fn=*/true);
  assert(alive_ran == 1);
  assert(alive_destroyed == 1);

  // PostIfAlive skips callable when dead, still destroys guard via GDestroyNotify.
  int dead_ran = 0;
  int dead_destroyed = 0;
  LinuxMainLoopDispatch::PostIfAlive(
      alive,
      [&dead_ran, guard = TrackedGuard(&dead_destroyed)]() { ++dead_ran; });
  alive->store(false);
  PumpMainLoopTasks(/*invoke_fn=*/true);
  assert(dead_ran == 0);
  assert(dead_destroyed == 1);

  // Even when main loop cancels without invoking function, GDestroyNotify runs.
  alive->store(true);
  int drop_ran = 0;
  int drop_destroyed = 0;
  LinuxMainLoopDispatch::PostIfAlive(
      alive,
      [&drop_ran, guard = TrackedGuard(&drop_destroyed)]() { ++drop_ran; });
  PumpMainLoopTasks(/*invoke_fn=*/false);
  assert(drop_ran == 0);
  assert(drop_destroyed == 1);
}

}  // namespace

extern "C" {

const char* g_get_tmp_dir(void) {
  return g_stub_tmp_dir.c_str();
}

void g_main_context_invoke_full(void* /*context*/,
                                gint /*priority*/,
                                GSourceFunc function,
                                gpointer data,
                                GDestroyNotify notify) {
  g_queued_tasks.push_back(QueuedMainLoopTask{function, data, notify});
}

void g_object_unref(gpointer /*object*/) {
  ++g_unref_count;
}

}  // extern "C"

namespace tamalock {

void SecureZeroize(void* ptr, size_t len) {
  if (ptr != nullptr && len > 0) {
    volatile unsigned char* p = static_cast<volatile unsigned char*>(ptr);
    for (size_t i = 0; i < len; ++i) {
      p[i] = 0;
    }
  }
}

bool FillSecureRandom(uint8_t* out, size_t len) {
  if (out == nullptr) return false;
  uint64_t seed = g_prng_counter.fetch_add(1);
  for (size_t i = 0; i < len; ++i) {
    seed = seed * 6364136223846793005ULL + 1442695040888963407ULL;
    out[i] = static_cast<uint8_t>((seed >> 32) & 0xFFU);
  }
  return true;
}

}  // namespace tamalock

int main() {
  const std::string root = MakeTempRoot();
  g_stub_tmp_dir = root + "/tmp";
  assert(mkdir(g_stub_tmp_dir.c_str(), 0700) == 0);

  TestSanitizeExtension();
  TestSanitizeAndDeduplicateExportName();
  TestStagingAndNoFollowFileOps(root);
  TestShareCleanupAndDirectChild(root);
  TestBundleTransfer(root);
  TestMainLoopDispatch();

  tamalock::LinuxPathGuard::RecursiveDeleteNoFollow(root);
  assert(!PathExistsNoFollow(root));
  std::puts("linux_helpers_test: PASS");
  return 0;
}
