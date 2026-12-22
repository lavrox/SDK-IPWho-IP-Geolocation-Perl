use strict;
use warnings;
use Test::More;
use IO::Socket::INET;

# Talks to a throw-away HTTP server on 127.0.0.1 using the real HTTP::Tiny,
# so the header and URL really go over a socket. No API key, no network.
plan skip_all => 'fork-based server test is skipped on Windows' if $^O eq 'MSWin32';

use WebService::IPWho;

# Never let a proxy in the environment catch the loopback requests.
delete @ENV{qw(http_proxy HTTP_PROXY https_proxy HTTPS_PROXY all_proxy ALL_PROXY)};

my $KEY = 'sk.LOCALTESTKEY';

my $listen = IO::Socket::INET->new(
    Listen => 5, LocalAddr => '127.0.0.1', LocalPort => 0, Proto => 'tcp', ReuseAddr => 1,
) or plan skip_all => "cannot listen on loopback: $!";
my $port = $listen->sockport;

pipe( my $rd, my $wr ) or die $!;
my $pid = fork();
die "fork: $!" unless defined $pid;

if ( !$pid ) {    # server
    alarm 60;       # never outlive a parent that died early: answer requests until killed, report each to the parent
    close $rd;
    select( ( select($wr), $| = 1 )[0] );
    while ( my $c = $listen->accept ) {
        my $request = '';
        while ( my $line = <$c> ) {
            $request .= $line;
            last if $line =~ /\A\r?\n\z/;
        }
        my ($path) = $request =~ m{\AGET (\S+) HTTP}m;
        ( my $oneline = $request ) =~ s/\r?\n/|/g;
        print {$wr} $oneline, "\n";

        my ( $status, $body, $extra ) = ( '200 OK', '{"success":true,"data":{"ip":"76.102.11.203","geoLocation":{"country":"United States","region":null,"city":null}}}', '' );
        if ( $path =~ m{/ip/missing} ) {
            ( $status, $body ) = ( '404 Not Found', '{"success":false,"message":"Invalid IP address"}' );
        }
        elsif ( $path =~ m{/ip/moved} ) {
            ( $status, $body, $extra ) = ( '302 Found', '', "Location: http://127.0.0.1:1/elsewhere\r\n" );
        }
        elsif ( $path =~ m{^/bulk/} ) {
            $body = '{"success":true,"data":{"responseArray":[{"success":true,"ip":"76.102.11.203","geoLocation":{"country":"United States"}},{"success":false,"ip":"999.1.1.1","message":"bad"}]}}';
        }
        my $len = length $body;
        print {$c} "HTTP/1.1 $status\r\nContent-Type: application/json\r\nContent-Length: $len\r\n${extra}Connection: close\r\n\r\n$body";
        close $c;
    }
    exit 0;
}

close $wr;
close $listen;
END { if ($pid) { local $?; kill 'TERM', $pid; waitpid $pid, 0 } }

my $ipwho = WebService::IPWho->new( api_key => $KEY, base_url => "http://127.0.0.1:$port", timeout => 5 );
my $seen = sub { my $l = <$rd>; defined $l ? $l : '' };

my $r = $ipwho->lookup('76.102.11.203');
my $req = $seen->();
is( $r->country, 'United States', 'lookup over a real socket' );
ok( !defined $r->city, 'null city' );
like( $req, qr{^GET /ip/76\.102\.11\.203 HTTP/1\.1\|}, 'request line' );
like( $req, qr{\|X-API-Key: \Q$KEY\E\|}i, 'X-API-Key header on the wire' );
unlike( $req, qr/apikey=/i, 'no apiKey query parameter' );
like( $req, qr{\|User-Agent: WebService-IPWho/0\.01}, 'user agent on the wire' );

my $rows = $ipwho->bulk( '76.102.11.203', '999.1.1.1' );
$req = $seen->();
like( $req, qr{^GET /bulk/76\.102\.11\.203%2C999\.1\.1\.1 HTTP}, 'bulk path on the wire' );
is( scalar @$rows, 2, 'two bulk rows' );
ok( !$rows->[1]->success, 'second row failed' );

my $ok = eval { $ipwho->lookup('missing'); 1 };
$req = $seen->();
ok( !$ok && ref $@ && $@->is_invalid_ip, '404 over a real socket is invalid_ip' );

$ok = eval { $ipwho->lookup('moved'); 1 };
$req = $seen->();
ok( !$ok && ref $@ && $@->type eq 'api' && $@->status == 302, 'a redirect is reported, not followed' );
$req = '';

my $dead = WebService::IPWho->new( api_key => $KEY, base_url => 'http://127.0.0.1:1', timeout => 2 );
$ok = eval { $dead->me; 1 };
ok( !$ok && ref $@ && $@->is_transport, 'connection refused is a transport error' );
unlike( "$@", qr/\Q$KEY\E/, 'no key in it' );

# A key sent over plain http to localhost does not go to a proxy, even if one is set.
{
    local $ENV{http_proxy} = 'http://127.0.0.1:1';
    my $viaenv = WebService::IPWho->new( api_key => $KEY, base_url => "http://127.0.0.1:$port", timeout => 5 );
    ok( !defined $viaenv->{ua}{http_proxy}, 'the loopback client ignores http_proxy' );
    my $r2 = eval { $viaenv->lookup('76.102.11.203') };
    ok( $r2, 'and still reaches the local server' ) or diag $@;
    $seen->();
}

done_testing;
