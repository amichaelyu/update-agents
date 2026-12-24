-- autoclose.lua: close a terminal shortly after its program finishes.
-- Failed programs (non-zero or missing exit code) stay open so their output can be read.
-- Run with: rex do ~/.config/rex/autoclose.lua --all   (started by the rex-autoclose.service systemd user unit)
local GRACE_S = 30

rex.on("terminal.child_exited", function(ctx, ev)
  if ev.exit_code ~= 0 then return end
  local session_id, block_id = ctx.session_id, ctx.block_id
  rex.after(GRACE_S, function()
    rex.call("block.close", { session_id = session_id, block_id = block_id })
  end)
end)
