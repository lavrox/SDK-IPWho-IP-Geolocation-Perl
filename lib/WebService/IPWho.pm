package WebService::IPWho;

use strict;
use warnings;

our $VERSION = '0.01';

use HTTP::Tiny ();
use JSON::PP   ();

use WebService::IPWho::Error;
use WebService::IPWho::Result;

use constant DEFAULT_BASE_URL => 'https://api.ipwho.org';

my $JSON = JSON::PP->new->utf8;

sub _usage { WebService::IPWho::Error->throw( type => 'usage', message => $_[0] ) }

sub new {
    my ( $class, %args ) = @_;

    my %known = map { $_ => 1 } qw(api_key base_url timeout ua allow_insecure);
    my @unknown = grep { !$known{$_} } sort keys %args;
    _usage( 'unknown option: ' . join( ', ', @unknown ) ) if @unknown;

    my $key = defined $args{api_key} ? $args{api_key} : '';
    $key =~ s/\A\s+|\s+\z//g;
    _usage('api_key is required') if $key eq '';
    _usage('api_key contains characters that are not allowed')
        if $key !~ /\A[\x21-\x7e]+\z/;

    my $base = defined $args{base_url} ? $args{base_url} : DEFAULT_BASE_URL;
    $base =~ s{/+\z}{};
    my $loopback = 0;
    my ( $scheme, $host ) = $base =~ m{\A(https?)://([^/?#@\s]+)(?:/[^?#\s]*)?\z}i
        or _usage('base_url must be an http(s) URL without user information, query or fragment');
    if ( lc $scheme eq 'http' && !$args{allow_insecure} ) {
        ( my $h = lc $host ) =~ s/:\d+\z//;
        _usage('base_url must use https (plain http is accepted only for localhost, or with allow_insecure => 1)')
            unless $h =~ /\A(?:localhost|127\.\d+\.\d+\.\d+|\[::1\])\z/;
        $loopback = 1 if $h =~ /\A(?:localhost|127\.\d+\.\d+\.\d+|\[::1\])\z/;
    }

    my $timeout = defined $args{timeout} ? $args{timeout} : 30;
    _usage('timeout must be a positive number')
        unless $timeout =~ /\A[0-9]+(?:\.[0-9]+)?\z/ && $timeout > 0;

    my $agent = "WebService-IPWho/$VERSION (Perl)";
    my $ua    = $args{ua};
    if ($ua) {
        _usage('ua must be an object with a get method') unless eval { $ua->can('get') };
    }
    else {
        $ua = HTTP::Tiny->new(
            agent        => $agent,
            timeout      => $timeout,
            max_redirect => 0,        # never forward the key header to another host
            verify_SSL   => 1,
            # A key sent over plain http to localhost must never go to a proxy.
            ( $loopback ? ( proxy => undef, http_proxy => undef ) : () ),
        );
    }

    # The key lives in a closure so that dumping the object cannot print it.
    my $self = bless {
        _key     => sub { $key },
        base_url => $base,
        agent    => $agent,
        ua       => $ua,
    }, $class;
    return $self;
}

# ---- public API ------------------------------------------------------------

sub lookup {
    my ( $self, $ip, %opts ) = @_;
    _usage('lookup needs an IP address')
        if !defined $ip || $ip !~ /\S/ || ref $ip;
    $ip =~ s/\A\s+|\s+\z//g;
    _usage('lookup needs an IP address') if $ip =~ /\A\.+\z/;
    my @bad = grep { $_ ne 'format' && $_ ne 'fields' } sort keys %opts;
    _usage( 'unknown option: ' . join( ', ', @bad ) ) if @bad;
    return $self->_single( '/ip/' . _escape($ip), \%opts );
}

sub me {
    my ($self) = @_;
    return $self->_single( '/me', {} );
}

sub bulk {
    my ( $self, @ips ) = @_;
    @ips = @{ $ips[0] } if @ips == 1 && ref $ips[0] eq 'ARRAY';
    _usage('bulk needs at least one IP address') unless @ips;
    for my $ip (@ips) {
        _usage('bulk addresses must be non-empty strings')
            if !defined $ip || ref $ip || $ip !~ /\S/ || $ip =~ /[\s,]/ || $ip =~ /\A\.+\z/;
    }

    my ( $payload, $status ) = $self->_get_json( '/bulk/' . _escape( join ',', @ips ), {} );
    my $data = $payload->{data};
    my $rows = ref $data eq 'HASH' ? $data->{responseArray} : undef;
    $self->_malformed( 'expected data.responseArray', $status ) unless ref $rows eq 'ARRAY';

    my @results;
    for my $row (@$rows) {
        $self->_malformed( 'expected an object for each bulk row', $status )
            unless ref $row eq 'HASH' && defined $row->{success};
        my $inner = ref $row->{data} eq 'HASH' ? $row->{data} : $row;
        my $msg   = $self->_text( $row->{message} );
        my $err   = $self->_text( $row->{error} );
        if ( !$row->{success} ) {
            # Keep the raw row free of the key too, not only the accessors.
            $inner = {%$inner};
            for my $field (qw(message error)) {
                $inner->{$field} = $self->_redact( $inner->{$field} )
                    if defined $inner->{$field} && !ref $inner->{$field};
            }
        }
        push @results, WebService::IPWho::Result->new(
            success => $row->{success},
            message => $msg,
            error   => $err,
            data    => $inner,
        );
    }
    return \@results;
}

# ---- internals -------------------------------------------------------------

sub _single {
    my ( $self, $path, $opts ) = @_;

    my %query;
    my $format = defined $opts->{format} ? lc $opts->{format} : 'json';
    _usage('format must be json, xml or csv') unless $format =~ /\A(?:json|xml|csv)\z/;
    $query{format} = $format if $format ne 'json';

    my $fields = $opts->{fields};
    $fields = join ',', @$fields if ref $fields eq 'ARRAY';
    _usage('fields must be a string or an array reference of names')
        if defined $fields && ref $fields;
    $query{get} = $fields if defined $fields && length $fields;

    return $self->_get_raw( $path, \%query ) if $format ne 'json';

    my ( $payload, $status ) = $self->_get_json( $path, \%query );
    my $data = $payload->{data};
    if ( !defined $data && exists $payload->{ip} ) {
        $data = $payload;    # a flat reply, with the fields at the top level
    }
    $self->_malformed( 'expected an object for data', $status )
        unless ref $data eq 'HASH' && !exists $data->{responseArray};

    return WebService::IPWho::Result->new(
        success => $payload->{success},
        message => $self->_text( $payload->{message} ),
        error   => $self->_text( $payload->{error} ),
        data    => $data,
    );
}

sub _get_raw {
    my ( $self, $path, $query ) = @_;
    my $res = $self->_send( $path, $query, '*/*' );
    my $body = defined $res->{content} ? $res->{content} : '';
    if ( $body =~ /\A\s*\{/ ) {
        # An error envelope sent with a 200 status: do not hand it back as data.
        my $maybe = eval { $JSON->decode($body) };
        if ( ref $maybe eq 'HASH' && defined $maybe->{success} && !$maybe->{success} ) {
            my $msg = $self->_text( $maybe->{message} ) // $self->_text( $maybe->{error} )
                // 'API returned success=false';
            $self->_fail( 'api', $msg, $res->{status}, $self->_text( $maybe->{error} ) );
        }
    }
    utf8::decode($body);
    return $self->_redact($body);
}

sub _get_json {
    my ( $self, $path, $query ) = @_;
    my $res = $self->_send( $path, $query, 'application/json' );

    my $payload = eval { $JSON->decode( $res->{content} // '' ) };
    $self->_fail( 'api', 'Invalid JSON response', $res->{status} )
        unless ref $payload eq 'HASH' && defined $payload->{success};

    if ( !$payload->{success} ) {
        my $msg = $self->_text( $payload->{message} )
            // $self->_text( $payload->{error} )
            // 'API returned success=false';
        $self->_fail( 'api', $msg, $res->{status}, $self->_text( $payload->{error} ) );
    }
    return ( $payload, $res->{status} );
}

# One GET. Returns the HTTP::Tiny-style hash for a 2xx answer, otherwise throws.
sub _send {
    my ( $self, $path, $query, $accept ) = @_;

    my $url = $self->{base_url} . $path;
    if ( $query && %$query ) {
        $url .= '?' . join '&', map { _escape($_) . '=' . _escape( $query->{$_} ) } sort keys %$query;
    }

    my $res = eval {
        $self->{ua}->get(
            $url,
            {
                headers => {
                    'X-API-Key'  => $self->{_key}->(),
                    'Accept'     => $accept,
                    'User-Agent' => $self->{agent},
                },
            }
        );
    };
    my $died = $@;
    $self->_fail( 'transport', 'Request failed: ' . ( ref $died ? 'unknown error' : $died ) )
        if !$res || ref $res ne 'HASH';

    my $status = $res->{status} || 0;
    if ( $status == 599 ) {
        my $why = defined $res->{content} ? $res->{content} : 'connection failed';
        $why =~ s/\s+\z//;
        $self->_fail( 'transport', 'Request failed: ' . $why );
    }
    return $res if $status >= 200 && $status < 300;

    # Non-2xx. Read the API's own message when the body has one.
    my $body = $res->{content};
    my $err  = eval { $JSON->decode( defined $body ? $body : '' ) };
    $err = {} unless ref $err eq 'HASH';
    my $code = $self->_text( $err->{error} );
    my $msg  = $self->_text( $err->{message} ) // $code;
    if ( !defined $msg ) {
        $msg = $self->_redact( defined $body ? $body : '' );    # before any cutting
        $msg =~ s/[^\x20-\x7e]+/ /g;
        $msg = substr( $msg, 0, 200 );
        $msg = $res->{reason} || 'Unknown API error' if $msg !~ /\S/;
    }

    my $type = $status == 404 ? 'invalid_ip'
             : $status == 429 ? 'rate_limit'
             : ( $status == 401 || $status == 403 ) ? 'auth'
             :                  'api';
    $self->_fail( $type, "HTTP $status: $msg", $status, $code );
}

sub _fail {
    my ( $self, $type, $message, $status, $code ) = @_;
    WebService::IPWho::Error->throw(
        type    => $type,
        message => $self->_redact($message),
        status  => $status,
        code    => $self->_redact($code),
    );
}

sub _malformed {
    my ( $self, $what, $status ) = @_;
    $self->_fail( 'api', "Malformed response: $what", $status );
}

sub _text {
    my ( $self, $value ) = @_;
    return ( defined $value && !ref $value && length $value ) ? $self->_redact($value) : undef;
}

sub _redact {
    my ( $self, $text ) = @_;
    return undef unless defined $text;
    my $key = $self->{_key}->();
    my $json_form = $JSON->encode( [$key] );
    $json_form =~ s/\A\["//;
    $json_form =~ s/"\]\z//;
    for my $form ( $key, _escape($key), $json_form ) {
        next unless length $form;
        $text =~ s/\Q$form\E/[REDACTED]/g;
    }
    return $text;
}

sub _escape {
    my ($value) = @_;
    $value = '' unless defined $value;
    utf8::encode($value) if utf8::is_utf8($value);
    $value =~ s/([^A-Za-z0-9\-._~])/sprintf( '%%%02X', ord $1 )/ge;
    return $value;
}

sub DESTROY { }

1;

__END__

=head1 NAME

WebService::IPWho - Client for the IPWho.org IP geolocation API

=head1 SYNOPSIS

    use WebService::IPWho;

    my $ipwho = WebService::IPWho->new( api_key => $ENV{IPWHO_API_KEY} );

    # One address: GET /ip/{ip}
    my $r = $ipwho->lookup('76.102.11.203');
    printf "%s: %s, %s (%s)\n", $r->ip, $r->city // 'unknown city',
        $r->region // 'unknown region', $r->country_code // '??';
    printf "ASN %s, %s\n", $r->asn // 'unknown', $r->asn_org // 'unknown';
    print "Time zone: ", $r->time_zone // 'unknown', "\n";

    # The caller's own address: GET /me
    my $me = $ipwho->me;

    # Several addresses in one request: GET /bulk/{ips}
    for my $row ( @{ $ipwho->bulk( '76.102.11.203', '1.1.1.1' ) } ) {
        if ( $row->success ) {
            print $row->ip, " ", $row->country // 'unknown country', "\n";
        }
        else {
            print $row->ip, " failed: ", $row->message, "\n";
        }
    }

=head1 DESCRIPTION

A small client for the L<IPWho.org|https://www.ipwho.org> IP geolocation API.
It looks up where an IPv4 or IPv6 address is: country, region, city,
coordinates, time zone, currency, flag, and the network (ASN, ISP,
organisation) that announces it.

It needs only L<HTTP::Tiny> and L<JSON::PP>, both in core Perl since 5.14 (your
installer upgrades them if yours are older than the versions this module
asks for). To use
C<https://>, which the API requires, HTTP::Tiny needs L<IO::Socket::SSL> and
L<Net::SSLeay>; this distribution lists them as prerequisites, so your
installer fetches them.

=head2 API key

Get a key at L<https://www.ipwho.org/free-plan>. The module sends it in the
C<X-API-Key> request header, so it never appears in a URL or in an error message. Read it from the environment or a config
file rather than writing it in your source.

=head1 METHODS

=head2 new

    my $ipwho = WebService::IPWho->new(
        api_key  => $key,                       # required
        timeout  => 30,                         # seconds, default 30
        base_url => 'https://api.ipwho.org',    # default
    );

Throws a L<WebService::IPWho::Error> of type C<usage> when the key is missing
or has characters that cannot go in a header. The key is never repeated in
that message.

C<base_url> must be C<https://>, with no user name, query or fragment. Plain
C<http://> is accepted for C<localhost> only (useful for tests), or anywhere
when you pass C<< allow_insecure => 1 >>. The client does not follow
redirects, so the key is never sent to a host you did not name.

C<ua> lets you supply your own user-agent object. It must have a C<get>
method that works like L<HTTP::Tiny/get>, and it must not follow redirects.
The key is passed to it as a header, so a custom user-agent that logs
headers will log the key.

=head2 lookup

    my $r = $ipwho->lookup('76.102.11.203');
    my $r = $ipwho->lookup( '2606:4700:4700::1111', fields => 'geoLocation,timezone' );

Looks up one IPv4 or IPv6 address and returns a L<WebService::IPWho::Result>.

Options:

=over 4

=item fields

A comma-separated string, or an array reference, naming the sections you want
(for example C<geoLocation,timezone>). Sent as the API's C<get> parameter.

=item format

C<json> (default), C<xml> or C<csv>. For C<xml> and C<csv>, C<lookup> returns
the response body as a plain string instead of an object, decoded as UTF-8
and otherwise as the API sent it (a CSV body can start with a byte-order mark).

=back

=head2 me

    my $r = $ipwho->me;

Looks up the address your request comes from, as the API sees it. It takes no
options: the API's C</me> endpoint does not accept C<fields> or C<format>.

=head2 bulk

    my $rows = $ipwho->bulk( '76.102.11.203', '1.1.1.1' );
    my $rows = $ipwho->bulk(@addresses);       # or an array reference

Looks up several addresses in one request and returns an array reference of
L<WebService::IPWho::Result> objects, one per address, in the order the API
returned them. One bad address does not fail the others: check
C<< $row->success >> on each row. A failed row carries its address in
C<< $row->ip >> and the reason in C<< $row->message >>.

=head1 ERRORS

Every failure is thrown with C<die> as a L<WebService::IPWho::Error>.
Use C<eval> or L<Try::Tiny> to catch it:

    my $r = eval { $ipwho->lookup($ip) };
    if ( my $err = $@ ) {
        die $err unless ref $err && $err->isa('WebService::IPWho::Error');
        if    ( $err->is_invalid_ip ) { warn "Not an address I can look up: $ip\n" }
        elsif ( $err->is_rate_limit ) { sleep 5; redo_later($ip) }
        else                          { warn "IPWho failed: $err\n" }
    }

HTTP 404 gives type C<invalid_ip>, 429 gives C<rate_limit>, 401 and 403 give
C<auth>. Network failures give C<transport>. The API key is removed from
every message.

=head1 NOTES

=over 4

=item *

C<region> and C<city> can be C<undef>, and so can C<currency> and several
other fields for some addresses. Test for C<undef> before you print or
compare.

=item *

The hashes returned by the section methods keep the API's own key names,
for example C<postal_Code>, C<flag_Icon> and C<asn_number>. They are not
renamed.

=item *

C<connection_type> is C<Cable/DSL>, C<Cellular>, C<Corporate>, C<Satellite>
or C<undef>. It describes the kind of network the address belongs to; it is
not a statement about what a particular address is used for.

=item *

Text fields come back as decoded Perl characters, so a name such as
C<Sao Paulo> with an accent needs an output layer, for example
C<< binmode STDOUT, ':encoding(UTF-8)' >>, before you print it.

=item *

Every call counts against your plan's quota. The tests that ship with this
module do not call the API.

=back

=head1 SEE ALSO

L<WebService::IPWho::Result>, L<WebService::IPWho::Error>,
L<https://www.ipwho.org/docs>, the same API in other languages at
L<https://github.com/lavrox>.

=head1 SUPPORT

Contact: L<https://www.ipwho.org/contact>.

=head1 AUTHOR

IPWho Contributors.

IPWho.org is a Lavrox network API. See L<https://lavrox.com>.

=head1 LICENSE

MIT License. See the F<LICENSE> file in the distribution.

=cut
