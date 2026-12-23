// Sends /download/<platform> to that platform's file in the latest GitHub release,
// so the site's download links never need a version number. The file is picked by its
// name: "win" with .msi, "mac" with .dmg (or a .zip in releases from before there were
// installers), and .apk for Android. If GitHub can't be reached or the file is missing,
// it falls back to the latest release page.
// Vercel's cache keeps each answer for 10 minutes, so GitHub is asked rarely.

const REPO = 'Fziyen/Voice_Lab';
const RELEASE_PAGE = `https://github.com/${REPO}/releases/latest`;

// Best match first.
const PLATFORMS = {
  windows: [/win.*\.msi$/i, /win.*\.zip$/i],
  macos: [/mac.*\.dmg$/i, /mac.*\.zip$/i],
  android: [/\.apk$/i],
};

async function latestAssetUrl(platform) {
  const patterns = PLATFORMS[platform];
  if (!patterns) return null;
  const headers = { Accept: 'application/vnd.github+json', 'User-Agent': 'voice-lab-site' };
  if (process.env.GITHUB_TOKEN) headers.Authorization = `Bearer ${process.env.GITHUB_TOKEN}`;
  const response = await fetch(`https://api.github.com/repos/${REPO}/releases/latest`, {
    headers,
    signal: AbortSignal.timeout(5000),
  });
  if (!response.ok) return null;
  const release = await response.json();
  for (const pattern of patterns) {
    const asset = (release.assets || []).find((a) => pattern.test(a.name));
    if (asset) return asset.browser_download_url;
  }
  return null;
}

module.exports = async function handler(req, res) {
  const platform = String((req.query && req.query.platform) || '').toLowerCase();
  let target = null;
  try {
    target = await latestAssetUrl(platform);
  } catch (_) {
    // GitHub unreachable: use the release page below.
  }
  res.statusCode = 302;
  res.setHeader('Location', target || RELEASE_PAGE);
  // Cache a found file for 10 minutes, a fallback for 1 minute.
  res.setHeader(
    'Cache-Control',
    target ? 'public, s-maxage=600, stale-while-revalidate=3600' : 'public, s-maxage=60',
  );
  res.end();
};

module.exports.latestAssetUrl = latestAssetUrl;
