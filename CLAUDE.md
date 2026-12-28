# Tiny Courier

## "build release" (or just "release")
When the owner says this, build the signed Google Play bundle without asking for a password. It works on any PC that is
signed in to GitHub as the owner (`gh auth login`): GitHub builds it, with the key stored there as repository secrets.
1. version/code in export_presets.cfg (every preset) must be higher than the one live on Google Play. Run the project's tests if the tools are on this PC.
2. GitHub builds what is on main: commit and push first (with the owner's OK).
3. `gh workflow run release.yml`, then `gh run list -L 1` for the run's number, `gh run watch <number> --exit-status`,
   `gh run download <number> --dir export`. The run fails by itself if the bundle is not signed with the upload key.
4. Tell the owner where the .aab is. The owner uploads it to Google Play.
- On the owner's main PC, where keystore.properties is filled in, `powershell -NoProfile -ExecutionPolicy Bypass -File tools/build_release.ps1` builds the same bundle without GitHub.
- "The signing key is not stored on GitHub yet": the owner runs tools/store_github_secrets.ps1 (lowgear repo) once on the main PC.
- `-f trial=true` tests the build with a throwaway key; Google Play refuses that bundle.
- Never print, copy or commit the key, its password or keystore.properties.
