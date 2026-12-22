package WebService::IPWho::Result;

use strict;
use warnings;

our $VERSION = '0.01';

# Wire sections returned by the API. The nested hashes keep the API's own key
# names (for example postal_Code and flag_Icon), unchanged.
my %SECTION = (
    geo_location => 'geoLocation',
    timezone     => 'timezone',
    flag         => 'flag',
    currency     => 'currency',
    connection   => 'connection',
    user_agent   => 'userAgent',
);

# Shortcuts into geoLocation.
my %GEO = (
    continent      => 'continent',
    continent_code => 'continentCode',
    country        => 'country',
    country_code   => 'countryCode',
    region         => 'region',
    city           => 'city',
    latitude       => 'latitude',
    longitude      => 'longitude',
);

sub new {
    my ( $class, %args ) = @_;
    return bless {
        success => $args{success},
        message => $args{message},
        error   => $args{error},
        data    => $args{data} || {},
    }, $class;
}

sub success { $_[0]{success} ? 1 : 0 }
sub message { $_[0]{message} }
sub error   { $_[0]{error} }
sub data    { $_[0]{data} }
sub ip      { $_[0]{data}{ip} }

for my $method ( keys %SECTION ) {
    my $wire = $SECTION{$method};
    no strict 'refs';
    *{$method} = sub { $_[0]{data}{$wire} };
}

for my $method ( keys %GEO ) {
    my $wire = $GEO{$method};
    no strict 'refs';
    *{$method} = sub {
        my $geo = $_[0]{data}{geoLocation};
        return ref $geo eq 'HASH' ? $geo->{$wire} : undef;
    };
}

sub asn {
    my $conn = $_[0]{data}{connection};
    return ref $conn eq 'HASH' ? $conn->{asn_number} : undef;
}

sub asn_org {
    my $conn = $_[0]{data}{connection};
    return ref $conn eq 'HASH' ? $conn->{asn_org} : undef;
}

sub time_zone {
    my $tz = $_[0]{data}{timezone};
    return ref $tz eq 'HASH' ? $tz->{time_zone} : undef;
}

1;

__END__

=head1 NAME

WebService::IPWho::Result - One IPWho.org lookup result

=head1 SYNOPSIS

    my $r = $ipwho->lookup('76.102.11.203');

    print $r->ip, "\n";
    print( ( $r->country // '?' ), " ", ( $r->country_code // '?' ), "\n" );
    print $r->city // 'no city for this address', "\n";
    print $r->geo_location->{postal_Code} // 'no postal code', "\n";
    print( ( $r->asn // '?' ), " ", ( $r->asn_org // '?' ), "\n" );

=head1 DESCRIPTION

An object holding the decoded reply for one IP address. L<WebService::IPWho/lookup>
and L<WebService::IPWho/me> return one; L<WebService::IPWho/bulk> returns a list
of them, one per address.

Fields the database does not know are C<undef>. In particular C<region> and
C<city> can be C<undef>, and C<currency> can be C<undef> for some addresses, so
check before you use them.

The section methods return the API's own hashes with the API's own key names,
including the mixed-case ones (C<postal_Code>, C<flag_Icon>, C<asn_number>).
The keys are not renamed. JSON true and false come back as L<JSON::PP::Boolean>
objects, which behave as 1 and 0 in Perl conditions.

=head1 METHODS

=head2 ip

The address this result is for.

=head2 success

True when the API reported success. For a L<WebService::IPWho/bulk> row,
false means that one address failed; see L</message, error>.

=head2 message, error

The API's message and error code for a failed bulk row. Otherwise C<undef>.

=head2 geo_location

Hash reference: C<continent>, C<continentCode>, C<country>, C<countryCode>,
C<capital>, C<region>, C<regionCode>, C<city>, C<postal_Code>, C<dial_code>,
C<is_in_eu>, C<latitude>, C<longitude>, C<accuracy_radius>.

=head2 timezone

Hash reference: C<time_zone>, C<abbr>, C<offset>, C<is_dst>, C<utc>,
C<current_time>.

=head2 flag

Hash reference: C<flag_Icon>, C<flag_unicode>.

=head2 currency

Hash reference: C<code>, C<symbol>, C<name>, C<name_plural>, C<hex_unicode>.
C<undef> for some addresses.

=head2 connection

Hash reference: C<asn_number>, C<asn_org>, C<isp>, C<org>, C<domain>,
C<connection_type>. C<connection_type> is one of C<Cable/DSL>, C<Cellular>,
C<Corporate>, C<Satellite>, or C<undef>.

=head2 user_agent

Hash reference describing the caller's browser, engine, OS, device and CPU,
as the API reports it for the request that made the lookup.

=head2 data

The whole decoded C<data> object as a hash reference, including any section
this class has no accessor for.

=head2 Shortcuts

C<continent>, C<continent_code>, C<country>, C<country_code>, C<region>,
C<city>, C<latitude> and C<longitude> read from L</geo_location>.
C<asn> and C<asn_org> read from L</connection>. C<time_zone> reads the IANA
zone name from L</timezone>. Each returns C<undef> when the value is missing.

=head1 AUTHOR

IPWho Contributors. Part of L<WebService::IPWho>, a client for
L<https://www.ipwho.org>.

=head1 LICENSE

MIT. See the F<LICENSE> file in the distribution.

=cut
