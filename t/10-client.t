use strict;
use warnings;
use utf8;
use Test::More;
use FindBin;
use lib "$FindBin::Bin/lib";
use MockUA;
use Scalar::Util qw(blessed);
use Data::Dumper ();

use WebService::IPWho;

my $KEY = 'sk.TESTKEY-abc/123+xyz';

sub client {
    my ( $ua, %extra ) = @_;
    return WebService::IPWho->new( api_key => $KEY, ua => $ua, %extra );
}

sub error_of {
    my ($code) = @_;
    my $ok = eval { $code->(); 1 };
    ok( !$ok, 'it died' ) or return;
    my $err = $@;
    ok( blessed $err && $err->isa('WebService::IPWho::Error'), 'with an IPWho error' )
        or diag "got: $err";
    return $err;
}

# ---- lookup -----------------------------------------------------------------
{
    my $ua = MockUA->new( status => 200, content => MockUA::slurp('lookup') );
    my $r  = client($ua)->lookup('76.102.11.203');

    my $req = $ua->last_request;
    is( $req->{url}, 'https://api.ipwho.org/ip/76.102.11.203', 'URL' );
    is( $req->{headers}{'X-API-Key'}, $KEY, 'key goes in the X-API-Key header' );
    unlike( $req->{url}, qr/apikey|sk\./i, 'key is not in the URL' );
    like( $req->{headers}{'User-Agent'}, qr{^WebService-IPWho/0\.01}, 'user agent' );

    isa_ok( $r, 'WebService::IPWho::Result' );
    is( $r->ip,           '76.102.11.203', 'ip' );
    is( $r->country,      'United States', 'country' );
    is( $r->country_code, 'US',            'country code' );
    is( $r->region,       'California',    'region' );
    is( $r->city,         'Los Altos',     'city' );
    is( $r->latitude,     37.3793,         'latitude' );
    is( $r->asn,          7922,            'asn' );
    is( $r->asn_org,      'Comcast Cable Communications, LLC', 'asn org' );
    is( $r->time_zone,    'America/Los_Angeles', 'time zone' );
    is( $r->geo_location->{postal_Code}, '94022', 'mixed-case wire key kept' );
    is( $r->flag->{flag_Icon}, "\x{1F1FA}\x{1F1F8}", 'flag decoded as characters' );
    is( $r->connection->{connection_type}, 'Cable/DSL', 'connection type' );
    ok( !$r->geo_location->{is_in_eu}, 'JSON false is false' );
    is( $r->success, 1, 'success' );
}

# ---- null fields ------------------------------------------------------------
{
    my $ua = MockUA->new( status => 200, content => MockUA::slurp('sparse') );
    my $r  = client($ua)->lookup('1.1.1.1');
    ok( !defined $r->region,   'region can be null' );
    ok( !defined $r->city,     'city can be null' );
    ok( !defined $r->country,  'country can be null' );
    ok( !defined $r->currency, 'currency can be null' );
    ok( !defined $r->timezone, 'missing section is undef' );
    ok( !defined $r->time_zone, 'time_zone shortcut is undef without the section' );
    is( $r->asn, 13335, 'asn still read' );
}

# ---- me, options ------------------------------------------------------------
{
    my $ua = MockUA->new( status => 200, content => MockUA::slurp('lookup') );
    client($ua)->me;
    is( $ua->last_request->{url}, 'https://api.ipwho.org/me', 'me URL' );

    client($ua)->lookup( '76.102.11.203', fields => [ 'geoLocation', 'timezone' ] );
    is( $ua->last_request->{url},
        'https://api.ipwho.org/ip/76.102.11.203?get=geoLocation%2Ctimezone', 'fields option' );

    client($ua)->lookup( '2606:4700:4700::1111' );
    is( $ua->last_request->{url},
        'https://api.ipwho.org/ip/2606%3A4700%3A4700%3A%3A1111', 'IPv6 path is encoded' );

    client($ua)->lookup( '76.102.11.203/../x?apiKey=1' );
    like( $ua->last_request->{url}, qr{/ip/76\.102\.11\.203%2F\.\.%2Fx%3FapiKey%3D1\z},
        'path injection is encoded' );

    client( $ua, base_url => 'https://gw.example.com/prefix/' )->lookup('76.102.11.203');
    is( $ua->last_request->{url}, 'https://gw.example.com/prefix/ip/76.102.11.203', 'base_url prefix' );
}

# ---- xml / csv --------------------------------------------------------------
{
    my $ua = MockUA->new( status => 200, content => "ip,country\n76.102.11.203,United States\n" );
    my $body = client($ua)->lookup( '76.102.11.203', format => 'CSV' );
    is( $ua->last_request->{url}, 'https://api.ipwho.org/ip/76.102.11.203?format=csv', 'format query' );
    like( $body, qr/^ip,country/, 'csv comes back as a string' );
    ok( !ref $body, 'not an object' );
}

# ---- bulk -------------------------------------------------------------------
{
    my $ua = MockUA->new( status => 200, content => MockUA::slurp('bulk') );
    my $rows = client($ua)->bulk( '76.102.11.203', '999.1.1.1', '1.1.1.1' );
    is( $ua->last_request->{url},
        'https://api.ipwho.org/bulk/76.102.11.203%2C999.1.1.1%2C1.1.1.1', 'bulk URL' );
    is( scalar @$rows, 3, 'three rows, in order' );
    is( $rows->[0]->country, 'United States', 'row 1' );
    ok( $rows->[0]->success, 'row 1 ok' );
    ok( !$rows->[1]->success, 'row 2 failed' );
    is( $rows->[1]->ip, '999.1.1.1', 'failed row keeps its ip' );
    is( $rows->[1]->message, 'Reserved range/Invalid IP address', 'failed row message' );
    ok( !defined $rows->[2]->city, 'row 3 city is null' );

    client($ua)->bulk( [ '76.102.11.203', '1.1.1.1' ] );
    like( $ua->last_request->{url}, qr{/bulk/76\.102\.11\.203%2C1\.1\.1\.1\z}, 'array reference accepted' );
}

# ---- HTTP errors ------------------------------------------------------------
{
    my $err = error_of( sub {
        client( MockUA->new( status => 404, reason => 'Not Found',
            content => '{"success":false,"message":"Invalid IP address","error":"INVALID_IP"}' ) )->lookup('nope');
    } );
    is( $err->type,   'invalid_ip',         '404 type' );
    is( $err->status, 404,                  '404 status' );
    is( $err->code,   'INVALID_IP',         'error code kept' );
    like( "$err", qr/Invalid IP address/, 'message' );
    ok( $err->is_invalid_ip, 'predicate' );

    $err = error_of( sub {
        client( MockUA->new( status => 429, content => '{"success":false,"message":"Rate limit exceeded"}' ) )->me;
    } );
    ok( $err->is_rate_limit, '429 is a rate limit' );

    $err = error_of( sub {
        client( MockUA->new( status => 401, content => '{"success":false,"message":"Invalid API key"}' ) )->me;
    } );
    ok( $err->is_auth, '401 is auth' );

    $err = error_of( sub {
        client( MockUA->new( status => 502, reason => 'Bad Gateway', content => "<html>\nbad gateway\n</html>" ) )->me;
    } );
    is( $err->type, 'api', '502 type' );
    like( "$err", qr/^HTTP 502: /, '502 message' );
    unlike( "$err", qr/\n/, 'no newlines from an HTML body' );

    $err = error_of( sub {
        client( MockUA->new( status => 301, content => '' ) )->me;
    } );
    like( "$err", qr/^HTTP 301/, 'a redirect is an error, never followed' );

    $err = error_of( sub {
        client( MockUA->new( status => 200, content => '{"success":false,"message":"Plan limit reached"}' ) )->me;
    } );
    is( $err->message, 'Plan limit reached', 'success:false in a 200' );
}

# ---- malformed replies ------------------------------------------------------
for my $case (
    [ 'not JSON',          'hello' ],
    [ 'JSON array',        '[]' ],
    [ 'no success flag',   '{"data":{"ip":"1.1.1.1"}}' ],
    [ 'data not object',   '{"success":true,"data":"x"}' ],
    [ 'no data',           '{"success":true}' ],
) {
    my ( $name, $content ) = @$case;
    my $err = error_of( sub { client( MockUA->new( status => 200, content => $content ) )->lookup('1.1.1.1') } );
    is( $err->type, 'api', "malformed ($name) is an api error" );
}
{
    my $err = error_of( sub {
        client( MockUA->new( status => 200, content => '{"success":true,"data":{"ip":"1.1.1.1"}}' ) )->bulk('1.1.1.1');
    } );
    like( "$err", qr/responseArray/, 'bulk without responseArray' );
}

# ---- transport failures -----------------------------------------------------
{
    my $err = error_of( sub {
        client( MockUA->new( status => 599, content => "Could not connect to 'api.ipwho.org:443': timed out\n" ) )->me;
    } );
    ok( $err->is_transport, '599 is transport' );
    my $ua = MockUA->new( status => 200, content => '' );
    $ua->{die} = "boom while using $KEY at somewhere line 1\n";
    $err = error_of( sub { client($ua)->me } );
    ok( $err->is_transport, 'a dying user agent is transport' );
    unlike( "$err", qr/\Q$KEY\E/, 'key redacted from transport text' );
    like( "$err", qr/\[REDACTED\]/, 'marked as redacted' );
}

# ---- key never leaks --------------------------------------------------------
{
    my $esc = 'sk.TESTKEY-abc%2F123%2Bxyz';
    for my $body (
        qq({"success":false,"message":"bad key $KEY","error":"$KEY"}),
        qq({"success":false,"message":"bad key $esc"}),
        qq({"success":false,"message":"bad key sk.TESTKEY-abc\\/123+xyz"}),
    ) {
        my $err = error_of( sub { client( MockUA->new( status => 403, content => $body ) )->me } );
        unlike( "$err", qr/TESTKEY/, 'message has no key' );
        unlike( $err->code // '', qr/TESTKEY/, 'code has no key' );
    }
    my $c = client( MockUA->new( status => 200, content => '' ) );
    local $Data::Dumper::Indent = 0;
    unlike( Data::Dumper::Dumper($c), qr/TESTKEY/, 'a dumped client does not show the key' );
}

# ---- usage errors -----------------------------------------------------------
{
    my $ua = MockUA->new( status => 200, content => MockUA::slurp('lookup') );
    for my $bad ( undef, '', '   ', "bad\nkey", "bad key", "k\x{e9}y" ) {
        my $err = error_of( sub { WebService::IPWho->new( api_key => $bad, ua => $ua ) } );
        is( $err->type, 'usage', 'bad key is a usage error' );
        unlike( "$err", qr/bad|k\x{e9}y/, 'the key is not echoed back' ) if defined $bad && length $bad && $bad =~ /\S/;
    }
    error_of( sub { WebService::IPWho->new( ua => $ua ) } );
    error_of( sub { WebService::IPWho->new( api_key => 'k', base_url => 'http://api.example.com' ) } );
    error_of( sub { WebService::IPWho->new( api_key => 'k', base_url => 'https://user:pw@api.example.com' ) } );
    error_of( sub { WebService::IPWho->new( api_key => 'k', base_url => 'https://api.example.com/?apiKey=x' ) } );
    error_of( sub { WebService::IPWho->new( api_key => 'k', base_url => 'ftp://api.example.com' ) } );
    error_of( sub { WebService::IPWho->new( api_key => 'k', timeout => 0 ) } );
    ok( eval { WebService::IPWho->new( api_key => 'k', base_url => 'http://127.0.0.1:8080' ) }, 'http allowed for loopback' );
    ok( eval { WebService::IPWho->new( api_key => 'k', base_url => 'http://gw.example.com', allow_insecure => 1 ) },
        'http allowed with allow_insecure' );

    my $c = client($ua);
    my @cases = (
        [ 'undef address'      => sub { $c->lookup(undef) } ],
        [ 'empty address'      => sub { $c->lookup('') } ],
        [ 'reference address'  => sub { $c->lookup( [] ) } ],
        [ 'dot-only address'   => sub { $c->lookup('..') } ],
        [ 'bad format'         => sub { $c->lookup( '1.1.1.1', format => 'yaml' ) } ],
        [ 'unknown option'     => sub { $c->lookup( '1.1.1.1', get => 'timezone' ) } ],
        [ 'bad fields'         => sub { $c->lookup( '1.1.1.1', fields => {} ) } ],
        [ 'no bulk addresses'  => sub { $c->bulk() } ],
        [ 'comma in bulk item' => sub { $c->bulk('1.1.1.1,8.8.4.4') } ],
        [ 'empty bulk item'    => sub { $c->bulk( '1.1.1.1', '' ) } ],
        [ 'dot bulk item'      => sub { $c->bulk( '1.1.1.1', '.' ) } ],
        [ 'unknown new option' => sub { WebService::IPWho->new( api_key => 'k', apikey => 'x' ) } ],
    );
    for my $case (@cases) {
        my ( $name, $code ) = @$case;
        my $before = scalar @{ $ua->{requests} };
        my $err = error_of($code);
        is( $err->type, 'usage', "$name is a usage error" );
        is( scalar @{ $ua->{requests} }, $before, "$name sent no request" );
    }
}

# ---- details found in review -------------------------------------------------
{
    # The key straddling the 200-character cut of a non-JSON error body.
    my $key = 'sk.SECRETKEY-0123456789';
    for my $pad ( 0, 150, 180, 190, 195, 199 ) {
        my $body = ( 'x' x $pad ) . $key . ' trailing';
        my $c = WebService::IPWho->new( api_key => $key, ua => MockUA->new( status => 502, content => $body ) );
        my $err = error_of( sub { $c->me } );
        unlike( "$err", qr/SECRETKEY|sk\.SEC|0123456789/, "no key fragment in a cut body (pad $pad)" );
    }

    # An error envelope inside a 200 xml/csv reply is an error, not data.
    my $err = error_of( sub {
        client( MockUA->new( status => 200, content => '{"success":false,"message":"Invalid key"}' ) )
            ->lookup( '1.1.1.1', format => 'csv' );
    } );
    is( $err->message, 'Invalid key', 'csv envelope error is thrown' );

    # A failed bulk row that echoes the key does not hold it anywhere.
    my $body = qq({"success":true,"data":{"responseArray":[{"success":false,"ip":"1.1.1.1","message":"bad $KEY","error":"$KEY"}]}});
    my $rows = client( MockUA->new( status => 200, content => $body ) )->bulk('1.1.1.1');
    unlike( Data::Dumper::Dumper( $rows->[0] ), qr/TESTKEY/, 'failed bulk row is clean, including its raw data' );
    is( $rows->[0]->message, 'bad [REDACTED]', 'message redacted' );

    # A malformed reply keeps the HTTP status.
    $err = error_of( sub { client( MockUA->new( status => 200, content => '{"success":true}' ) )->lookup('1.1.1.1') } );
    is( $err->status, 200, 'malformed reply carries the status' );
}

# ---- the real HTTP::Tiny is configured not to follow redirects --------------
{
    my $c = WebService::IPWho->new( api_key => 'k' );
    is( $c->{ua}{max_redirect}, 0, 'default user agent does not follow redirects' );
    ok( $c->{ua}{verify_SSL}, 'default user agent verifies certificates' );
}

done_testing;
