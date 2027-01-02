@moduledoc """
tsuuchi-deliver: empties an outbox through one mail server, again and again, in a program of its own, because sending holds a program while it waits.

Its settings are the app `tsuuchi`'s: `outbox.dir`, `outbox.every_ms`,
`outbox.tries`, and `mail.host`, `mail.port`, `mail.kept`, `mail.user` and
`mail.password_file`. With the word `once` it empties the outbox once and ends.
"""

use("settei")
use("tsuuchi", %i[channel deliver send_mail])

@doc """
settings: what the program runs with when it is told nothing: a mail server on this machine.

    settings[:mail][:kept] #=> "none"
"""
def settings()
  {
    outbox: {dir: "", every_ms: 5000, tries: 12},
    mail: {
      host: "127.0.0.1",
      port: 2525,
      kept: "none",
      user: "",
      password_file: ""
    }
  }
end

@doc """
pass: Sends what waits in the outbox once, and prints what came of it.
"""
def pass(set, ch)
  out = deliver(
    set[:outbox][:dir],
    (m) -> send_mail(ch, m),
    now_ms,
    set[:outbox][:tries]
  )
  if out[:sent] + out[:undelivered] > 0
    write_stdout(unlines([json_stringify(out)]))
  end
end

@doc """
again: Sends what waits in the outbox again and again.
"""
def again(set, ch)
  pass(set, ch)
  sleep_for(set[:outbox][:every_ms])
  again(set, ch)
end

@doc """
main: Delivers the outbox, once or without end.
"""
def main()
  set = settei::read("tsuuchi", settings)
  if set[:outbox][:dir] == ""
    raise(:bad_settings, "outbox.dir is not set")
  end
  ch = channel(set[:mail])
  if argv == ["once"]
    pass(set, ch)
  else
    again(set, ch)
  end
end
