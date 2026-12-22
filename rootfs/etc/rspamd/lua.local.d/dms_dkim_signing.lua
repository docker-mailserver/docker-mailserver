-- Rspamd signs mail from loopback (`sign_networks` in `dkim_signing.conf`). Only mail from `sendmail`
-- (milter macro `daemon_name` is `PICKUP`, see `master.cf`) and from authenticated users is meant to be
-- signed: not mail that an SMTP client delivers to loopback (e.g. Fetchmail), nor mail redirected by Sieve.
--
-- This is not a settings rule, as Rspamd applies only the first matching one, so that a rule of the user
-- would switch this check off (and this check the rule of the user).

rspamd_config:register_symbol({
  name = 'DMS_NO_DKIM_SIGNING',
  type = 'prefilter',
  -- Settings rules with `symbols_enabled` or `groups_enabled` turn off all other symbols, except those with this flag:
  flags = 'explicit_disable',
  callback = function(task)
    local ip = task:get_from_ip()
    local address = ip and ip:is_valid() and tostring(ip)
    if address ~= '127.0.0.1' and address ~= '::1' then return end
    if task:get_user() then return end

    local from_sendmail = tostring(task:get_request_header('MTA-Name')) == 'PICKUP'
    if from_sendmail and not task:has_header('X-Sieve-Redirected-From') then return end

    task:disable_symbol('DKIM_SIGNED')
  end,
})
