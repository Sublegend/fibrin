use strict; use warnings; use IO::Socket::INET;
my $c = IO::Socket::INET->new(PeerAddr=>'10.91.0.20', PeerPort=>9200, Proto=>'tcp') or die $!;
open my $fh, '<:raw', '/tmp/payload.bin' or die $!;
while (read($fh, my $buf, 16384)) { print $c $buf; }
close $fh; close $c;
