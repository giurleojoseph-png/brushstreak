#!/bin/bash
# Puts everything in out/ on its own branch, so results can be read while the job is still running.
cd out || exit 0
[ -d .git ] || git init -q -b results
git add -A
git -c user.name=ci -c user.email=ci@users.noreply.github.com commit -q --allow-empty -m "Results for $GITHUB_SHA"
git push -qf "https://x-access-token:${TOKEN}@github.com/${GITHUB_REPOSITORY}" "HEAD:refs/heads/ci-$OS"
