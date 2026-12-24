-- Rspamd signs mail from loopback (`sign_networks` in `dkim_signing.conf`). Only mail from `sendmail`, DMARC
-- reports (milter macro `daemon_name` is `PICKUP` or `DMARC_REPORT`) and mail from authenticated users is meant
-- to be signed: not mail that an SMTP client delivers to loopback (e.g. Fetchmail), nor mail redirected by Sieve.
--
-- This is not a settings rule, as Rspamd applies only the first matching one, so that a rule of the user
-- would switch this check off (and this check the rule of the user).

-- The report service restricts the envelope sender only, so do not sign any other address in `From`.
local function from_is_envelope_sender(task)
  local header, envelope = task:get_from('mime'), task:get_from('smtp')
  if not (header and envelope and #header == 1 and #task:get_header_full('From') == 1) then return false end
  return header[1].addr:lower() == envelope[1].addr:lower()
end

rspamd_config:register_symbol({
  name = 'DMS_NO_DKIM_SIGNING',
  type = 'prefilter',
  -- Settings rules with `symbols_enabled` or `groups_enabled` turn off all other symbols, except those with this flag:
  -- `ignore_passthrough`: run after another prefilter has set a result, as `DKIM_SIGNED` does.
  flags = 'explicit_disable,ignore_passthrough',
  callback = function(task)
    local ip = task:get_from_ip()
    local address = ip and ip:is_valid() and tostring(ip)
    if address ~= '127.0.0.1' and address ~= '::1' then return end
    if task:get_user() then return end

    local daemon = tostring(task:get_request_header('MTA-Name'))
    if daemon == 'PICKUP' and not task:has_header('X-Sieve-Redirected-From') then return end
    if daemon == 'DMARC_REPORT' and from_is_envelope_sender(task) then return end

    task:disable_symbol('DKIM_SIGNED')
  end,
})
