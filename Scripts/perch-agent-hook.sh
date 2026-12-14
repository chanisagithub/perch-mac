#!/bin/sh
# Perch coding agent hook helper — fast, non-blocking, loopback-only, privacy-preserving.
# Exits cleanly (< 6 ms) when Perch is not running.
CFG="$HOME/Library/Application Support/Perch/agent-listener.json"
[ -r "$CFG" ] || exit 0

AGENT="${1:-claude}"
/usr/bin/perl -MJSON::PP -MIO::Socket::INET -MIO::Select -MFile::Basename -e '
  use strict;
  use warnings;
  my ($cfg_path, $agent) = @ARGV;
  eval {
    open my $cf, "<", $cfg_path or exit 0;
    local $/;
    my $cfg = decode_json(<$cf> // "");
    close $cf;
    my $port  = $cfg->{port}  or exit 0;
    my $token = $cfg->{token} or exit 0;

    my $raw = <STDIN> // "";
    exit 0 unless length $raw;
    my $in = decode_json($raw);
    exit 0 unless ref($in) eq "HASH";

    my $sid   = $in->{session_id}      // "";
    my $event = $in->{hook_event_name} // "";
    exit 0 unless length($sid) && length($event);

    my $cwd = $in->{cwd} // "";
    my $project = length($cwd) ? File::Basename::basename($cwd) : "Session";

    # Whitelist strictly non-sensitive metadata; never forward prompts or code.
    my %out = (
      agent           => $agent,
      session_id      => "$sid",
      hook_event_name => "$event",
      project         => "$project",
    );
    $out{notification_type} = "$in->{notification_type}" if defined $in->{notification_type};
    $out{reason}            = "$in->{reason}"            if defined $in->{reason};

    my $body = encode_json(\%out);
    my $sock = IO::Socket::INET->new(
      PeerAddr => "127.0.0.1",
      PeerPort => int($port),
      Proto    => "tcp",
      Timeout  => 0.4,
    ) or exit 0;

    my $req = "POST /event HTTP/1.1\r\n"
            . "Host: 127.0.0.1:$port\r\n"
            . "Authorization: Bearer $token\r\n"
            . "Content-Type: application/json\r\n"
            . "Content-Length: " . length($body) . "\r\n"
            . "Connection: close\r\n\r\n"
            . $body;
    print $sock $req;
    $sock->flush();
    if (IO::Select->new($sock)->can_read(0.3)) {
      my $buf;
      sysread($sock, $buf, 64);
    }
    close $sock;
  };
  exit 0;
' "$CFG" "$AGENT" >/dev/null 2>&1
exit 0
