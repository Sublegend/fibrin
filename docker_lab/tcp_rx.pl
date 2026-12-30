use strict; use warnings; use IO::Socket::INET;
my $s = IO::Socket::INET->new(LocalPort=>9200, Proto=>'tcp', Listen=>1, ReuseAddr=>1) or die $!;
my $c = $s->accept();
open my $fh, '>:raw', '/tmp/tcp_out.bin' or die $!;
while (read($c, my $buf, 16384)) { print $fh $buf; }
close $fh; close $c; close $s;
