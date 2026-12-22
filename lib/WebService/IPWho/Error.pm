package WebService::IPWho::Error;

use strict;
use warnings;

our $VERSION = '0.01';

use overload
    '""'     => sub { $_[0]->message },
    'bool'   => sub { 1 },
    fallback => 1;

sub new {
    my ( $class, %args ) = @_;
    return bless {
        type    => $args{type}    || 'api',
        message => defined $args{message} ? $args{message} : 'Unknown error',
        status  => $args{status},
        code    => $args{code},
    }, $class;
}

sub type    { $_[0]{type} }
sub message { $_[0]{message} }
sub status  { $_[0]{status} }
sub code    { $_[0]{code} }

sub is_invalid_ip { $_[0]{type} eq 'invalid_ip' }
sub is_rate_limit { $_[0]{type} eq 'rate_limit' }
sub is_auth       { $_[0]{type} eq 'auth' }
sub is_transport  { $_[0]{type} eq 'transport' }

sub throw {
    my $class = shift;
    die $class->new(@_);
}

1;

__END__

=head1 NAME

WebService::IPWho::Error - Exception object thrown by WebService::IPWho

=head1 SYNOPSIS

    use Scalar::Util qw(blessed);

    my $result = eval { $ipwho->lookup('76.102.11.203') };
    if ( my $err = $@ ) {
        if ( blessed $err && $err->isa('WebService::IPWho::Error') ) {
            warn "IPWho error (", $err->type, "): ", $err->message, "\n";
            sleep 1 if $err->is_rate_limit;
        }
        else {
            die $err;
        }
    }

=head1 DESCRIPTION

Every failure raised by L<WebService::IPWho> is an object of this class. It
stringifies to its message, so C<die $err> and C<print "$err"> both work.
The API key is removed from every message before the object is built.

=head1 METHODS

=head2 type

One of C<invalid_ip> (HTTP 404), C<rate_limit> (HTTP 429), C<auth> (HTTP 401
or 403), C<transport> (the request never got an HTTP answer), C<usage> (the
caller passed bad arguments) or C<api> (any other failure, including a JSON
reply with C<success: false> or a reply that is not valid JSON).

=head2 message

Human-readable text. It never contains the API key.

=head2 status

The HTTP status code, or C<undef> when there was none (a usage mistake, or
a failure before any reply).

=head2 code

The machine-readable C<error> value from the API's reply, when it sent one.

=head2 is_invalid_ip, is_rate_limit, is_auth, is_transport

True when L</type> has that value.

=head1 AUTHOR

IPWho Contributors. Part of L<WebService::IPWho>, a client for
L<https://www.ipwho.org>.

=head1 LICENSE

MIT. See the F<LICENSE> file in the distribution.

=cut
