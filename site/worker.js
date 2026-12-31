// FontDesk download page worker.
// The HTML file holds the last known release values. When the page loads, the
// worker reads the newest GitHub release that has a DMG file and writes its
// version, file size and download link into the page. If GitHub does not
// answer, the page keeps the values from the HTML file.

const RELEASES_URL = "https://api.github.com/repos/vanderminnen/FontDesk/releases?per_page=10";
const CACHE_KEY = "https://fontdesk-release-cache.invalid/latest-release.json";
const RELEASE_CACHE_SECONDS = 300;
const PAGE_CACHE_SECONDS = 60;

function escapeHTML(value) {
  return String(value)
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;");
}

function formatMegabytes(bytes) {
  return (bytes / (1024 * 1024)).toFixed(1) + " MB";
}

// Return { version, size, name, url } for the newest release with a DMG asset.
async function latestRelease() {
  let cache = null;
  try {
    cache = caches.default;
    const hit = await cache.match(CACHE_KEY);
    if (hit) return await hit.json();
  } catch (error) {
    cache = null;
  }

  const response = await fetch(RELEASES_URL, {
    headers: {
      Accept: "application/vnd.github+json",
      "User-Agent": "FontDesk-download-page",
    },
  });
  if (!response.ok) throw new Error("GitHub returned " + response.status);
  const releases = await response.json();

  let release = null;
  for (const item of releases) {
    if (!item || item.draft || item.prerelease) continue;
    const version = String(item.tag_name || "").replace(/^[vV]/, "");
    if (!version) continue;
    const name = "FontDesk-" + version + ".dmg";
    const asset = (item.assets || []).find(
      (entry) => entry && entry.name === name && entry.browser_download_url
    );
    if (asset && Number(asset.size) > 0) {
      release = {
        version,
        size: Number(asset.size),
        name,
        url: String(asset.browser_download_url),
      };
      break;
    }
  }
  if (!release) throw new Error("No release with a DMG file");

  if (cache) {
    try {
      await cache.put(
        CACHE_KEY,
        new Response(JSON.stringify(release), {
          headers: {
            "Content-Type": "application/json",
            "Cache-Control": "max-age=" + RELEASE_CACHE_SECONDS,
          },
        })
      );
    } catch (error) {
      // Cache is optional. The page still gets the release values.
    }
  }
  return release;
}

function applyRelease(html, release) {
  const url = escapeHTML(release.url);
  const version = escapeHTML(release.version);
  const size = escapeHTML(formatMegabytes(release.size));
  const name = escapeHTML(release.name);
  return html
    .replace(/(<a\b[^>]*\bdata-release-link\b[^>]*\bhref=")[^"]*(")/g, "$1" + url + "$2")
    .replace(/(<span data-release-version>)[^<]*(<\/span>)/g, "$1" + version + "$2")
    .replace(/(<span data-release-size>)[^<]*(<\/span>)/g, "$1" + size + "$2")
    .replace(/(<strong data-release-file>)[^<]*(<\/strong>)/g, "$1" + name + "$2");
}

export default {
  async fetch(request, env) {
    const asset = await env.ASSETS.fetch(request);
    const contentType = asset.headers.get("Content-Type") || "";
    if (asset.status !== 200 || !contentType.includes("text/html")) {
      return asset;
    }

    let html = await asset.text();
    let source = "fallback";
    try {
      const release = await latestRelease();
      html = applyRelease(html, release);
      source = "live";
    } catch (error) {
      // Keep the release values that are in the HTML file.
    }

    const headers = new Headers(asset.headers);
    headers.delete("Content-Length");
    headers.delete("ETag");
    headers.delete("Last-Modified");
    headers.set("Cache-Control", "public, max-age=" + PAGE_CACHE_SECONDS);
    headers.set("X-FontDesk-Release", source);
    return new Response(html, { status: asset.status, headers });
  },
};
