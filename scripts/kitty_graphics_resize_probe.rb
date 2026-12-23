# frozen_string_literal: true

# Diagnostic for Kitty image storage across a full-screen clear.
# Run this as a standalone program inside Ghostty, not inside SlovoKlad.
#
# It transmits a small RGBA image once, places it, waits for Enter, clears
# the screen with CSI 2J (the kind of clear a TUI may perform), then tries
# to place the same stored image again without retransmitting its pixels.
#
# The Kitty placement acknowledgement distinguishes a retained image (OK)
# from an image that was discarded (ENOENT).

require 'base64'
require 'io/console'

WIDTH = 96
HEIGHT = 48
IMAGE_ID = ((Process.pid << 12) ^ Object.new.object_id) & 0xFFFF_FFFF
PLACEMENT_ID = 1

def write_sequence(sequence)
  STDOUT.write(sequence)
  STDOUT.flush
end

def read_graphics_reply(timeout: 1.5)
  deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + timeout
  response = +''.b

  while Process.clock_gettime(Process::CLOCK_MONOTONIC) < deadline
    remaining = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)
    ready = IO.select([STDIN], nil, nil, remaining)
    break unless ready

    chunk = STDIN.read_nonblock(1024, exception: false)
    next if chunk == :wait_readable
    break if chunk.nil?

    response << chunk
    break if response.include?("\e\\")
  end

  response
end

def transmit_image
  pixels = String.new(capacity: WIDTH * HEIGHT * 4, encoding: Encoding::BINARY)
  HEIGHT.times do |y|
    WIDTH.times do |x|
      color = ((x / 8 + y / 8).even? ? [255, 170, 0, 255] : [20, 100, 230, 255])
      pixels << color.pack('C4')
    end
  end

  encoded = Base64.strict_encode64(pixels)
  chunks = encoded.scan(/.{1,4096}/)

  chunks.each_with_index do |chunk, index|
    more = index == chunks.length - 1 ? 0 : 1
    header = if index.zero?
               "a=t,f=32,s=#{WIDTH},v=#{HEIGHT},i=#{IMAGE_ID},m=#{more},q=2;"
             else
               "m=#{more},q=2;"
             end
    write_sequence("\e_G#{header}#{chunk}\e\\")
  end
end

def place_image
  write_sequence("\e[3;3H")
  write_sequence("\e_Ga=p,i=#{IMAGE_ID},p=#{PLACEMENT_ID},C=1,q=0;\e\\")
  read_graphics_reply
end

console = IO.console
abort 'Run this from an interactive terminal.' unless console

console.raw do
  begin
    write_sequence("\e[?1049h\e[2J")
    transmit_image
    first_reply = place_image

    write_sequence("\e[8;1HInitial placement reply: #{first_reply.inspect}")
    write_sequence("\e[10;1HImage is visible? Press Enter to simulate a TUI clear...")

    loop do
      char = STDIN.read(1)
      break if char == "\r" || char == "\n"
    end

    write_sequence("\e[2J")
    second_reply = place_image

    write_sequence("\e[8;1HPlacement after CSI 2J: #{second_reply.inspect}")
    write_sequence("\e[10;1HIf the image is visible again, storage survived the clear.")
    write_sequence("\e[11;1HPress any key to exit.")

    STDIN.read(1)
  ensure
    write_sequence("\e_Ga=d,d=I,i=#{IMAGE_ID},q=2;\e\\")
    write_sequence("\e[?1049l")
  end
end
