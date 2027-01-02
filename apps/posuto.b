@moduledoc """
posuto: a mail server for a test, on this machine alone. It keeps each message it is sent as a line of JSON on its standard output, and delivers nothing to anyone.
"""

use("tsuuchi", [:parse])
use("tsuuchi/posuto", %i[opened_at taken])

@doc """
main: Takes letters in on a port, for tests.
"""
def main()
  box = opened_at(to_int(argv[0] or "2525"))
  again(box)
end

@doc """
again: Prints every letter that arrives, without end.
"""
def again(box)
  map(
    fn(text)
      m = parse(text)
      write_stdout(
        unlines(
          [
            json_stringify(
              {to: m[:headers]["to"], subject: m[:subject], text: m[:text]}
            )
          ]
        )
      )
    end,
    taken(box, nil)
  )
  again(box)
end
