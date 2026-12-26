@moduledoc """
tsuuchi (通知, notification) — a message to a person: composed, sent by mail, and read back.

`compose` makes a message and refuses one that could carry a second header.
`post` puts it in an outbox, a directory, so whoever has something to say
never waits for a mail server. `deliver` empties the outbox through a
`channel`: what was sent is gone, and what was not is tried again later, less
and less often. A message keeps its own name through every try, so a mail
server that saw it twice can tell.

    validate("a@b.example") #=> "a@b.example"
"""

use("hizuke", %i[from_day_number month_name weekday_of_day_number zero_pad])
use("jisho", [:merge])
use("kyohi", [:raised])
use("moji", %i[lines lower])
use("retsu", %i[chunk find_first first is_empty last size])
use("shinsuu", %i[base64_alphabet bytes_base64])
use("tsuuchi/posuto", %i[opened taken])

def refuse(why)
  raise(:refused, why)
end

def one_line?(text)
  size(filter((b) -> b < 32 or b == 127, text_bytes(text))) == 0
end

@doc """
validate: a mail address, or a refusal: one `@` with something on each side, a dot after it, and nothing a header or a command could be broken with.

    raised(() -> validate("a b@c.example")) #=> :refused
    raised(() -> validate("a@localhost")) #=> :refused
"""
def validate(address)
  parts = split(address, "@")
  odd = filter((c) -> contains?(" <>,;:\\\"()[]", c), chars(address))
  if not one_line?(address) or
      size(parts) != 2 or
      parts[0] == "" or
      not contains?(parts[1], ".") or
      starts_with?(parts[1], ".") or
      ends_with?(parts[1], ".") or
      not is_empty(odd) or
      starts_with?(address, "-") or
      size(chars(address)) > 254
    refuse("that is not a mail address")
  end
  address
end

@doc """
compose: a message in plain text, from one address to one other. It is given a name of its own.

    compose({from: "a@h.example", to: "b@h.example", subject: "s", text: "t", id: "1", at: 0})[:id] #=> "1@h.example"
"""
def compose(parts)
  from = validate(parts[:from])
  subject = parts[:subject]
  if not one_line?(subject) or subject == ""
    refuse("a subject is one line")
  end
  {
    from:,
    to: validate(parts[:to]),
    subject:,
    text: parts[:text],
    id: "#{parts[:id]}@#{last(split(from, "@"))}",
    at: parts[:at]
  }
end

def day_names()
  %w[Sun Mon Tue Wed Thu Fri Sat]
end

@doc """
mail_date: a moment as mail writes it.

    mail_date(0) #=> "Thu, 01 Jan 1970 00:00:00 +0000"
"""
def mail_date(ms)
  day_number = floor(ms / 86_400_000) + 719_163
  d = from_day_number(day_number)
  s = floor(ms / 1000) % 86400
  two = (n) -> zero_pad(n, 2)
  month = join(take(3, chars(month_name(d[1]))), "")
  time = join(map(two, [floor(s / 3600), floor(s / 60) % 60, s % 60]), ":")
  "#{day_names[weekday_of_day_number(day_number)]}, #{two(d[2])} #{month} #{d[0]} #{time} +0000"
end

def crlf(rows)
  join(map((r) -> "#{r}#{bytes_text([13, 10])}", rows), "")
end

@doc """
mail_text: a message as it goes over the wire. The subject and the text are base64, so no letter in them is read as anything but itself.
"""
def mail_text(m)
  body = map(
    (g) -> join(g, ""),
    chunk(chars(bytes_base64(text_bytes(m[:text]))), 76)
  )
  crlf(
    append(
      [
        "From: <#{m[:from]}>",
        "To: <#{m[:to]}>",
        "Subject: =?UTF-8?B?#{bytes_base64(text_bytes(m[:subject]))}?=",
        "Date: #{mail_date(m[:at])}",
        "Message-ID: <#{m[:id]}>",
        "Auto-Submitted: auto-generated",
        "MIME-Version: 1.0",
        "Content-Type: text/plain; charset=utf-8",
        "Content-Transfer-Encoding: base64",
        ""
      ],
      body
    )
  )
end

def unbase64(text)
  places = reduce((acc, i) -> assoc(acc, base64_alphabet[i], i), {}, range(64))
  known = filter((n) -> n != nil, map((c) -> get(places, c), chars(text)))
  flat = map(
    fn(g)
      n = reduce((acc, i) -> acc * 64 + i, 0, append(g, zeros(4 - size(g))))
      take(size(g) - 1, [floor(n / 65536), floor(n / 256) % 256, n % 256])
    end,
    chunk(known, 4)
  )
  bytes_text(reduce((a, b) -> append(a, b), [], flat)) or
    refuse("the text is not UTF-8")
end

def zeros(n)
  map((_i) -> 0, range(n))
end

def word_in(text)
  if starts_with?(text, "=?UTF-8?B?")
    unbase64(split(text, "?")[3])
  else
    text
  end
end

@doc """
parse: a message read back from the wire: its headers by their names in small letters, its subject and its text.
"""
def parse(text)
  rows = lines(replace(text, bytes_text([13]), ""))
  gap = find_first((i) -> rows[i] == "", range(size(rows)))
  if gap.nil?
    refuse("the message has no end to its headers")
  end
  headers = reduce(
    fn(acc, r)
      name = first(split(r, ":"))
      value = join(drop(size(chars(name)) + 1, chars(r)), "")
      assoc(acc, lower(name), trim(value))
    end,
    {},
    take(gap, rows)
  )
  body = drop(gap + 1, rows)
  {
    headers:,
    subject: word_in(headers["subject"] or ""),
    text: if headers["content-transfer-encoding"] == "base64"
      unbase64(join(body, ""))
    else
      join(body, line_break)
    end
  }
end

@doc """
channel: how mail leaves: the server's `host` and `port`, whose name and password file open it, and how it is `kept` private: `tls` from the first byte, `starttls` before anything is said, or `none`, which is for a server on this machine alone.

    raised(() -> channel({host: "mail.example", port: 25, kept: "none"})) #=> :bad_settings
"""
def channel(config)
  kept = config[:kept] or "tls"
  if not contains?(" tls starttls none ", " #{kept} ")
    raise(:bad_settings, "mail is kept by tls, starttls or none")
  end
  if kept == "none" and
      not contains?(" 127.0.0.1 localhost ", " #{config[:host]} ")
    raise(:bad_settings, "mail in the clear stays on this machine")
  end
  merge({user: "", password_file: ""}, merge(config, {kept:}))
end

def quoted(text)
  "\"#{replace(replace(text, "\\", "\\\\"), "\"", "\\\"")}\""
end

@doc """
curl_words: what curl is told, in a file of its own, so a password is never on a command line another process may read.
"""
def curl_words(ch, m, file)
  scheme = if ch[:kept] == "tls"
    "smtps"
  else
    "smtp"
  end
  rows = [
    "url = #{quoted("#{scheme}://#{ch[:host]}:#{ch[:port]}")}",
    "mail-from = #{quoted(m[:from])}",
    "mail-rcpt = #{quoted(m[:to])}",
    "upload-file = #{quoted(file)}",
    "max-time = 30",
    "silent",
    "show-error"
  ]
  private_too = if ch[:kept] == "none"
    []
  else
    ["ssl-reqd"]
  end
  opened = if ch[:user] == ""
    []
  else
    word = trim(read_file(ch[:password_file]))
    ["user = #{quoted("#{ch[:user]}:#{word}")}"]
  end
  unlines(append(rows, private_too, opened))
end

def told_files(ch, m)
  dir = temp_dir("mail")
  file = path_join(dir, "message")
  told = path_join(dir, "words")
  write_file(file, mail_text(m))
  write_file(told, curl_words(ch, m, file))
  {dir:, told:}
end

def why_not(got)
  if got.status != 0
    "curl #{got.status}: #{trim(got.stderr)}"
  end
end

@doc """
send_mail: one message through a channel, now: nil when the server took it, and what went wrong when it did not. It holds the whole program while it waits, so it belongs in a program of its own, never in one that answers requests.
"""
def send_mail(ch, m)
  files = told_files(ch, m)
  got = exec_within(40000, "curl", "--config", files[:told])
  rm_rf(files[:dir])
  why_not(got)
rescue e
  e.message
end

@doc """
post: a message put in an outbox, to leave when `deliver` next empties it.
"""
def post(dir, m)
  mkdir_p(dir)
  path = path_join(dir, "#{digest_hex("sha256", m[:id])}.json")
  write_file(
    "#{path}.new",
    json_stringify({"message" => m, "tries" => 0, "next" => 0})
  )
  rename_file("#{path}.new", path)
end

@doc """
wait_after: how long a message rests after so many tries, in milliseconds: a minute, doubling, up to six hours.

    map(wait_after, [1, 2, 3, 20]) #=> [60000, 120000, 240000, 21600000]
"""
def wait_after(tries)
  blue::min(21_600_000, 60000 * shift_left(1, blue::min(10, tries - 1)))
end

@doc """
deliver: an outbox emptied through `send_one`, which answers nil when a message left. One that did not rests and is tried again, and after `most` tries it is set aside under `undelivered`, never lost. Answers how many were sent, wait, and were set aside.
"""
def deliver(dir, send_one, now, most)
  mkdir_p(path_join(dir, "undelivered"))
  paths = filter(
    (p) -> ends_with?(p, ".json") and not contains?(p, "/undelivered/"),
    walk_dir(dir)
  )
  went = map(
    fn(p)
      held = json_read(read_file(p))
      if held["next"] > now
        :waits
      else
        m = held["message"]
        why = send_one(
          {
            from: m["from"],
            to: m["to"],
            subject: m["subject"],
            text: m["text"],
            id: m["id"],
            at: m["at"]
          }
        )
        tries = held["tries"] + 1
        if why.nil?
          rm_rf(p)
          :sent
        else
          after = merge(
            held,
            {"tries" => tries, "next" => now + wait_after(tries), "why" => why}
          )
          write_file("#{p}.new", json_stringify(after))
          rename_file("#{p}.new", p)
          if tries >= most
            rename_file(
              p,
              path_join(path_join(dir, "undelivered"), last(split(p, "/")))
            )
            :undelivered
          else
            :waits
          end
        end
      end
    end,
    paths
  )
  counted = (what) -> size(filter((w) -> w == what, went))
  {
    sent: counted(:sent),
    waits: counted(:waits),
    undelivered: counted(:undelivered)
  }
end

def a_message()
  compose(
    {
      from: "door@h.example",
      to: "ada@h.example",
      subject: "Olá, a device joined",
      text: unlines(["A device joined: 1Password. ✅", ".", "It was at 10:00."]),
      id: "77",
      at: 1_798_300_800_000
    }
  )
end

test "a message reads back as it was written, whatever is in it"
  back = parse(mail_text(a_message))
  assert back[:subject] == a_message[:subject]
  assert back[:text] == a_message[:text]
  assert back[:headers]["to"] == "<ada@h.example>"
  assert back[:headers]["message-id"] == "<77@h.example>"
  assert back[:headers]["date"] == "Sat, 26 Dec 2026 16:00:00 +0000"
  assert parse(mail_text(assoc(a_message, :text, "")))[:text] == ""
end

test "a message somebody else wrote is read too, and one with no end is refused"
  plain = parse(
    unlines(["Subject: hello", "To: b@h.example", "", "one", "two"])
  )
  assert plain[:subject] == "hello"
  assert take(2, lines(plain[:text])) == %w[one two]
  assert parse(unlines(["To: b@h.example", "", "x"]))[:subject] == ""
  assert raised(() -> parse("Subject: hello")) == :refused
end

test "no part of a message can add a header or a second reader"
  cr = bytes_text([13, 10])
  given = (more) -> merge(a_message, merge({id: "1"}, more))
  assert raised(() -> compose(given({subject: "a#{cr}Bcc: x@y.example"}))) ==
    :refused
  assert raised(() -> compose(given({to: "a@b.example#{cr}x"}))) == :refused
  assert raised(() -> compose(given({to: "a@b.example,c@d.example"}))) ==
    :refused
  assert raised(() -> compose(given({to: "-oX@b.example"}))) == :refused
  assert raised(() -> compose(given({from: "a@b@c.example"}))) == :refused
end

test "a password is told to curl in a file and never without a private line", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  dir = temp_dir("channel")
  write_file(path_join(dir, "word"), unlines(["p\"w"]))
  ch = channel(
    {
      host: "mail.example",
      port: 465,
      user: "door",
      password_file: path_join(dir, "word")
    }
  )
  words = curl_words(ch, a_message, "/m")
  assert contains?(words, "user = \"door:p\\\"w\"")
  assert contains?(words, "url = \"smtps://mail.example:465\"")
  assert contains?(words, "ssl-reqd")
  start = curl_words(assoc(ch, :kept, "starttls"), a_message, "/m")
  assert contains?(start, "smtp://mail.example")
  assert contains?(start, "ssl-reqd")
  odd = {host: "mail.example", port: 465, kept: "maybe"}
  assert raised(() -> channel(odd)) == :bad_settings
end

test "what was not sent is tried again, less and less often, and never lost", {
  kind: :integration,
  allow: %i[entropy filesystem]
}
  dir = temp_dir("outbox")
  post(dir, a_message)
  post(dir, a_message)
  down = (_m) -> "the server is away"
  assert deliver(dir, down, 0, 3) == {sent: 0, waits: 1, undelivered: 0}
  sent = cell([])
  up = fn(m)
    cell_put(sent, append(cell_get(sent), [m]))
    nil
  end
  assert deliver(dir, up, 59999, 3)[:waits] == 1
  assert deliver(dir, up, 60000, 3)[:sent] == 1
  assert cell_get(sent) == [a_message]
  assert deliver(dir, up, 60001, 3) == {sent: 0, waits: 0, undelivered: 0}
  post(dir, a_message)
  assert deliver(dir, down, 0, 1)[:undelivered] == 1
  assert size(walk_dir(path_join(dir, "undelivered"))) == 1
end

test "a message sent through a channel arrives as it was written", {
  kind: :integration,
  allow: %i[entropy filesystem network process]
}
  box = opened
  ch = channel({host: "127.0.0.1", port: box[:port], kept: "none"})
  files = told_files(ch, a_message)
  sh_exec("curl --config '#{files[:told]}' >/dev/null 2>&1 &")
  took = taken(box, nil)
  assert size(took) == 1
  back = parse(took[0])
  assert back[:subject] == a_message[:subject]
  assert back[:text] == a_message[:text]
end

test "a server that is away is a reason, not a crash", {
  kind: :integration,
  allow: %i[entropy filesystem network process]
}
  ch = channel({host: "127.0.0.1", port: 1, kept: "none"})
  assert contains?(send_mail(ch, a_message), "curl 7")
  assert why_not(exec_within(1000, "true")).nil?
end

test "a password file that is gone is a reason too", {
  kind: :integration,
  allow: %i[entropy filesystem process]
}
  ch = channel(
    {
      host: "mail.example",
      port: 465,
      user: "door",
      password_file: "/no/such/file"
    }
  )
  assert contains?(send_mail(ch, a_message), "/no/such/file")
end
