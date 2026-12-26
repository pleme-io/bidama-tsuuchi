@moduledoc """
shiyou (仕様): what tsuuchi keeps and what it owes. This is the one place to change first; `spec/check.b` holds it against the code.

    size(promises) #=> 8
"""

use("retsu", [:size])

@doc """
promises: What tsuuchi keeps. Each `name` is the name of a test, and `says` is the promise in plain words.

    promises[0][:name] #=> "a message reads back as it was written, whatever is in it"
"""
def promises()
  [
    {
      name: "a message reads back as it was written, whatever is in it",
      says: "no letter in a message is changed on the way"
    },
    {
      name: "no part of a message can add a header or a second reader",
      says: "what a person typed never becomes part of the envelope"
    },
    {
      name: "a password is told to curl in a file and never without a private line",
      says: "the mail password is never on a command line nor on an open line"
    },
    {
      name: "what was not sent is tried again, less and less often, and never lost",
      says: "a mail server that is away delays a letter and never loses it"
    },
    {
      name: "a message sent through a channel arrives as it was written",
      says: "a letter goes through a real mail conversation"
    },
    {
      name: "a server that is away is a reason, not a crash",
      says: "a failure says why"
    },
    {
      name: "a postbox keeps what is sent, a line that begins with a dot too",
      says: "a test can read the mail a service sent"
    },
    {
      name: "a postbox nobody writes to says so",
      says: "a test that waits for mail ends"
    }
  ]
end

@doc """
owed: What tsuuchi wants and has not built, in building order: a `name` for the test that will hold it, what it `says`, and the names it comes `after`.

    size(owed) #=> 0
"""
def owed()
  []
end
