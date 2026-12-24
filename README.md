# update-agents

Rootless systemd user services that keep a Rex server on your tailnet and up to
date, on machines where you don't have root.

- **rex-update**: weekly. Installs the newest Rex (`rex` plus helpers like
  `rex-net-tailscale`) from Superlogical's signed apt repo into `~/.local/bin`.
  It waits until no terminal is busy before restarting `rex.service`, and rolls
  back if the new server doesn't come up with Tailscale running.
- **ts-update**: weekly. Installs the newest stable Tailscale static build into
  `~/.local/bin` and restarts `tailscaled.service`, rolling back if it doesn't
  reach Running.
- **farm-keeper**: for several machines that share an NFS home. Runs
  `tailscaled` and Rex on exactly one of them and fails over to another,
  coordinating through a lease file in the shared home. How it decides is
  explained at the top of `bin/farm-keeper`.

## Install

1. Put Rex in `~/.local/bin/rex` (extract `usr/bin/*` from the `.deb`).
   rex-update keeps it current from then on. For farm-keeper, also put
   Tailscale's static `tailscale` and `tailscaled` in `~/.local/bin` and sign
   in once.
2. Write the config:
   ```sh
   mkdir -p ~/.config/update-agents
   cp env.example ~/.config/update-agents/env
   $EDITOR ~/.config/update-agents/env
   ```
   Set `REX_TAILNET_NAME`. Set the `KEEPER_*` values only for a farm-keeper
   setup.
3. Run `./install.sh`. With farm-keeper, run it on one node, since the home is
   shared. Re-run it after a `git pull` or an edit to the config. It never
   restarts a running service.
4. Run `loginctl enable-linger` on every machine, so the services keep running
   after you log out.

Without `KEEPER_PEERS`, `install.sh` sets up only `rex`, `rex-autoclose` and
`rex-update`, and starts Rex at login. With it, it also installs `tailscaled`,
`ts-update` and farm-keeper, and farm-keeper decides which node runs Rex.

## Use

```sh
farm-keeper status      # lease holder, services here, recent events
farm-keeper claim       # move the services to this node now
rex-update --check      # what an update would install (also ts-update --check)
rex-update --force      # update even if a terminal is busy
```

Logs are in `journalctl --user -u <unit>` and
`~/.local/state/{farm-keeper,rex-update,ts-update}/log`.
