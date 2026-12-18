---
name: maintenance
description: Load before upgrading, bumping, redeploying, restarting, rebuilding or pinning anything on a host (bb, apps, services, packages), or before any systemctl restart/stop. The source of truth is the host's own function and script definitions, not this file.
---

# Maintenance

The source of truth is the **definition** of the command that does the job on that host (its
function, script or module), not documentation and not memory. Hosts differ and are custom.

Before acting:

1. Find the command that owns the change (`type <cmd>`, `which <cmd>`, then read the script or
   the module that defines it). Use what it defines; do not substitute a raw `systemctl`/`npm`.
2. Read it instead of running it with `--help`; scripts here may ignore flags and act.
3. Restarts interrupt running work, your own thread included. Check what is running (`bb lanes now`)
   and get the person's OK if anything else is. Run restarts detached and read the log.
4. Report old and new values and the commands run, so it can be rolled back.
