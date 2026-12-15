(function () {
  // ---- Config ----------------------------------------------------------
  // If hosted on GitHub Pages (https://<user>.github.io/<repo>/), the repo
  // and release URLs are detected automatically. Otherwise set data-repo on
  // <body> above to "owner/repo".
  const body = document.body;
  const version = body.dataset.version || "1.0.0";
  let repo = (body.dataset.repo || "").trim();

  const host = location.hostname;
  if (host.endsWith(".github.io")) {
    const user = host.split(".")[0];
    const seg = location.pathname.split("/").filter(Boolean)[0];
    repo = seg ? `${user}/${seg}` : `${user}/${user}.github.io`;
  }
  if (!repo || repo.startsWith("YOUR_GITHUB/")) {
    repo = repo || "YOUR_GITHUB/menubar-calendar";
  }

  const base = `https://github.com/${repo}`;
  const downloadUrl = `${base}/releases/latest/download/MenubarCalendar.dmg`;
  const releasesUrl = `${base}/releases/latest`;

  document.getElementById("downloadBtn").href = downloadUrl;
  document.getElementById("releaseLink").href = releasesUrl;
  document.getElementById("repoLink").href = base;
  document.getElementById("repoLink2").href = base;
  document.getElementById("versionText").textContent = version;
})();
