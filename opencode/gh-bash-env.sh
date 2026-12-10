# BASH_ENV: sourced by non-interactive bash; exports GH_TOKEN from compose secret.
# Needed because opencode daemon spawns tool shells with filtered env dropping it.
if [ -r /run/secrets/github_pat ]; then
    GH_TOKEN="$(cat /run/secrets/github_pat)"
    export GH_TOKEN
fi
