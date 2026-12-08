# BASH_ENV script (see Dockerfile): sourced by every non-interactive bash
# in the sandbox. Exports GH_TOKEN for gh from the compose secret so agent
# tool shells get it even though the opencode service daemon spawns them
# with a filtered environment that drops GH_TOKEN, and docker exec shells
# never see sandbox-entry's exports. No-op when the secret is absent
# (e.g. at image build time). Plain git still uses gh-askpass.
if [ -r /run/secrets/github_pat ]; then
    GH_TOKEN="$(cat /run/secrets/github_pat)"
    export GH_TOKEN
fi
