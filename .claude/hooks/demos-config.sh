#!/usr/bin/env sh
# SessionStart hook: tells Claude where this user's feature demos go, or that it must ask first.
# The folder is stored per clone in git config (shared by all worktrees, never committed):
#   git config godotchess.demosDir "<absolute folder>"
dir=$(git -C "${CLAUDE_PROJECT_DIR:-.}" config --get godotchess.demosDir 2>/dev/null)
if [ -n "$dir" ]; then
  echo "Feature demos folder for this user: $dir. Every new visual feature gets a demo saved there (CLAUDE.md, section Demos)."
else
  echo "DEMOS NOT CONFIGURED: this user has not chosen where feature demos are saved. Before starting the next task they ask for, ask them with AskUserQuestion where to save demos (suggest a folder outside the repo, e.g. ~/Desktop/godot_chess_demos), then save it with: git config godotchess.demosDir \"<absolute path>\". Ask only once. See CLAUDE.md, section Demos."
fi
