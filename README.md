# dotfiles

Adam's shell settings for bash on Debian and Ubuntu, and aptdate.

- `bashrc`: a long history and the robbyrussell prompt from oh-my-zsh. The arrow turns red after a failed command, and inside a git repo the prompt shows the branch, with a yellow cross while anything is uncommitted.
- `inputrc`: Up and Down search the history for commands that start with what is typed. Tab lists every match, ignores case and never rings the bell.
- `aptdate-install.sh`: installs aptdate, a friendly `apt` update command, and the reminder that shows how long it has been since it last ran. `curl -L 20goto10.run | bash` runs the published copy.
- `install`: sets it all up.

## Install

On this computer:

```bash
git clone git@github.com:adambraimbridge/dotfiles.git ~/Projects/adambraimbridge/dotfiles
~/Projects/adambraimbridge/dotfiles/install
```

On other computers, over ssh, from a computer that has the repo:

```bash
./install root@host-one.local root@host-two.local
```

Each host gets a copy in `~/.dotfiles`. Run the same command again after a change to send it out.

`install` links `~/.inputrc` to the repo's copy and adds one line to the end of `~/.bashrc` that loads `bashrc`, so the distribution's own `.bashrc` stays as it is. It keeps the old files beside the new ones, with `.before-dotfiles-` and the date in their names. It installs aptdate only where it is missing, as aptdate updates itself.

## aptdate

This repo is where aptdate is published: 20goto10.run sends `curl` and `wget`, and `/aptdate`, to `aptdate-install.sh` on `master`, so a push here is a release. The gist it used to live in now only runs this copy.

Installed copies of aptdate check the published installer for a newer version. They compare the parts between the `cat > "$WORK_DIR/aptdate" <<'APTDATE'` and `APTDATE` lines, and between the `reminder.sh` and `REMINDER` lines, so the installer keeps that layout: both parts inside the one file.
