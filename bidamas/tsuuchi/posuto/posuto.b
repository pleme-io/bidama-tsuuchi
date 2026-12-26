@moduledoc """
tsuuchi/posuto (ポスト, a postbox) — a mail server for a test: it takes what is sent to it and keeps it, so a loop that goes through a person's mail is walked to its end with nobody's mail in it.

It listens on this machine alone, speaks as much SMTP as a sender needs, and
delivers nothing to anyone.

    said_back("NOOP") #=> "250 ok"
"""

use("kyohi", [:raised])
use("moji", [:lower])
use("retsu", %i[first is_empty size])

@doc """
said_back: what the server answers a line of a sender with.

    said_back("DATA") #=> "354 go on"
    said_back("VRFY x") #=> "502 no"
"""
def said_back(line)
  word = lower(first(split(line, " ")))
  answers = {
    "ehlo" => "250 posuto",
    "helo" => "250 posuto",
    "mail" => "250 ok",
    "rcpt" => "250 ok",
    "rset" => "250 ok",
    "noop" => "250 ok",
    "data" => "354 go on",
    "quit" => "221 bye"
  }
  get(answers, word) or "502 no"
end

def told_to(conn, line)
  tcp_write(conn, text_bytes("#{line}#{bytes_text([13, 10])}"))
end

def ready(handle, patience)
  came = if patience.nil?
    net_wait([[handle, :read]])
  else
    net_wait([[handle, :read]], patience)
  end
  if is_empty(came)
    raise(:timeout, "nobody said anything")
  end
end

def heard_until(conn, held, ending, patience)
  text = bytes_text(held) or ""
  if contains?(text, ending)
    held
  else
    ready(conn, patience)
    more = tcp_read(conn, 65536)
    if more.nil?
      raise(:closed, "the sender left")
    end
    heard_until(conn, append(held, more), ending, patience)
  end
end

def line_of(conn, held, patience)
  got = heard_until(conn, held, line_break, patience)
  text = bytes_text(got)
  line = first(split(text, line_break))
  [replace(line, bytes_text([13]), ""), drop(size(text_bytes(line)) + 1, got)]
end

def undotted(text)
  join(
    map(
      fn(l)
        if starts_with?(l, "..")
          join(drop(1, chars(l)), "")
        else
          l
        end
      end,
      split(text, line_break)
    ),
    line_break
  )
end

def talked(conn, held, patience, took)
  got = line_of(conn, held, patience)
  told_to(conn, said_back(got[0]))
  word = lower(first(split(got[0], " ")))
  if word == "quit"
    took
  elsif word == "data"
    ending = "#{bytes_text([13, 10])}.#{bytes_text([13, 10])}"
    all = heard_until(conn, got[1], ending, patience)
    text = first(split(bytes_text(all), ending))
    more = drop(size(text_bytes("#{text}#{ending}")), all)
    told_to(conn, "250 kept")
    talked(conn, more, patience, append(took, [undotted(text)]))
  else
    talked(conn, got[1], patience, took)
  end
end

@doc """
opened: a postbox, listening on a free port of this machine: its listener and its port.
"""
def opened()
  opened_at(0)
end

@doc """
opened_at: a postbox on a port of this machine; port 0 picks a free one.
"""
def opened_at(port)
  l = tcp_listen("127.0.0.1:#{port}")
  {listener: l, port: tcp_port(l)}
end

@doc """
taken: the messages one sender leaves in a postbox, as they came over the wire. Each wait is at most `patience` milliseconds, or as long as it takes when that is nil.
"""
def taken(box, patience)
  conn = waited(box[:listener], patience)
  told_to(conn, "220 posuto")
  took = talked(conn, [], patience, [])
  tcp_close(conn)
  took
end

def waited(l, patience)
  ready(l, patience)
  tcp_accept(l) or waited(l, patience)
end

def dialled(port, rows)
  conn = tcp_connect("127.0.0.1:#{port}", 2000)
  map((r) -> told_to(conn, r), rows)
  conn
end

test "a postbox keeps what is sent, a line that begins with a dot too", {
  kind: :integration,
  allow: [:network]
}
  box = opened
  conn = dialled(
    box[:port],
    [
      "EHLO me",
      "MAIL FROM:<a@h.example>",
      "RCPT TO:<b@h.example>",
      "DATA",
      "Subject: s",
      "",
      "..one",
      ".",
      "QUIT"
    ]
  )
  took = taken(box, nil)
  tcp_close(conn)
  assert size(took) == 1
  assert contains?(took[0], "Subject: s")
  assert ends_with?(took[0], ".one")
  assert not contains?(took[0], "..one")
end

test "a postbox nobody writes to says so", {
  kind: :integration,
  allow: [:network]
}
  assert raised(() -> taken(opened, 10)) == :timeout
end

test "a sender who leaves in the middle is told apart from one who is slow", {
  kind: :integration,
  allow: [:network]
}
  box = opened
  tcp_close(dialled(box[:port], ["EHLO me"]))
  conn = waited(box[:listener], 1000)
  assert raised(() -> heard_until(conn, [], "QUIT", 1000)) == :closed
end
