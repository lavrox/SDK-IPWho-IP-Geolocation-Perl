# WebService::IPWho

Perl client for the [IPWho.org](https://www.ipwho.org) IP geolocation API.
Look up where an IPv4 or IPv6 address is (country, region, city, coordinates,
time zone, currency, flag) and which network it belongs to (ASN, ISP, organisation).

- Product: [ipwho.org](https://www.ipwho.org)
- API docs: [ipwho.org/docs](https://www.ipwho.org/docs)
- API key: [ipwho.org/free-plan](https://www.ipwho.org/free-plan)
- Live API host: `https://api.ipwho.org`

## Install

From CPAN, once released:

```bash
cpanm WebService::IPWho
```

From a checkout:

```bash
perl Makefile.PL && make && make test && make install
```

Needs Perl 5.14 or later. The only dependencies are `HTTP::Tiny` and `JSON::PP`
(both in core Perl since 5.14) plus `IO::Socket::SSL` and `Net::SSLeay`, which `HTTP::Tiny`
uses for `https://`. `cpanm` installs those for you.

## Quick start

```perl
use WebService::IPWho;

my $ipwho = WebService::IPWho->new( api_key => $ENV{IPWHO_API_KEY} );

my $r = $ipwho->lookup('76.102.11.203');          # GET /ip/{ip}
printf "%s: %s, %s (%s)\n", $r->ip,
    $r->city // 'unknown city', $r->region // 'unknown region', $r->country_code // '??';
printf "AS%s %s\n", $r->asn // '?', $r->asn_org // '?';
print "Time zone: ", $r->time_zone // 'unknown', "\n";

my $me = $ipwho->me;                               # GET /me

my $rows = $ipwho->bulk( '76.102.11.203', '1.1.1.1' );   # GET /bulk/{ips}
for my $row (@$rows) {
    print $row->success ? $row->ip . ' ' . ( $row->country // 'unknown' )
                        : $row->ip . ' failed: ' . $row->message, "\n";
}
```

The client sends your key in the `X-API-Key` header, so it is never part of a
URL.

## Things to know

- `region` and `city` can be `undef`, and `currency` can be `undef` for some
  addresses. Test before you use them.
- The section hashes (`geo_location`, `timezone`, `flag`, `currency`,
  `connection`, `user_agent`) keep the API's own key names, such as
  `postal_Code`, `flag_Icon` and `asn_number`. They are not renamed.
- `connection_type` is `Cable/DSL`, `Cellular`, `Corporate`, `Satellite` or
  `undef`.
- `bulk` returns one result per address, in the order the API returned them. One bad address does not
  fail the rest: check `$row->success`.
- Failures are thrown as `WebService::IPWho::Error` objects with `type`
  (`invalid_ip`, `rate_limit`, `auth`, `transport`, `usage` or `api`), `status`,
  `code` and `message`. The key is removed from every message.
- Text fields are decoded characters, so add an output layer such as
  `binmode STDOUT, ':encoding(UTF-8)'` before printing place names.
- The client does not follow redirects, and refuses plain `http://` except for
  `localhost`.
- `lookup` accepts `fields => 'geoLocation,timezone'` (or an array
  reference) and `format => 'xml' | 'csv'`. For `xml` and `csv` it returns the
  body as a string.

Full documentation is in the POD: `perldoc WebService::IPWho`.

## Tests

```bash
prove -l t
```

The tests need no API key and make no network calls to the API. They use a
stand-in user agent and a throw-away server on `127.0.0.1`.

A live check, which uses lookups from your quota:

```bash
IPWHO_API_KEY=your_key perl -Ilib examples/lookup.pl 76.102.11.203
```

## License

MIT. See [LICENSE](LICENSE).

---

[IPWho.org](https://www.ipwho.org) is a [Lavrox](https://lavrox.com) network API.
