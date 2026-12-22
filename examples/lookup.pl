#!/usr/bin/env perl
# Usage:  IPWHO_API_KEY=... perl -Ilib examples/lookup.pl [ip ...]
use strict;
use warnings;
use WebService::IPWho;

binmode STDOUT, ':encoding(UTF-8)';    # place names can be non-ASCII

my $key = $ENV{IPWHO_API_KEY} or die "Set IPWHO_API_KEY first.\n";
my $ipwho = WebService::IPWho->new( api_key => $key );

my @ips = @ARGV ? @ARGV : ('76.102.11.203');

my $r = eval { $ipwho->lookup( $ips[0] ) };
if ( my $err = $@ ) {
    die "Lookup failed: $err\n";
}

# region and city can be null, so default them.
printf "%s is in %s, %s, %s\n", $r->ip, $r->city // '(no city)', $r->region // '(no region)', $r->country // '(no country)';
printf "Coordinates: %s, %s\n", $r->latitude // '?', $r->longitude // '?';
printf "Network: AS%s %s\n", $r->asn // '?', $r->asn_org // '?';
printf "Time zone: %s\n", $r->time_zone // '?';
printf "Currency: %s\n", ( $r->currency && $r->currency->{code} ) // '(none)';

if ( @ips > 1 ) {
    print "\nBulk:\n";
    for my $row ( @{ $ipwho->bulk(@ips) } ) {
        if ( $row->success ) { printf "  %s  %s\n", $row->ip, $row->country // '(no country)' }
        else                 { printf "  %s  failed: %s\n", $row->ip, $row->message // 'unknown' }
    }
}
