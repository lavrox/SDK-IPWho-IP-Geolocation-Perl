package MockUA;

# A stand-in for HTTP::Tiny. It records each request and returns a canned reply.
use strict;
use warnings;
use File::Basename ();
use File::Spec;

my $FIXTURES = File::Spec->catdir( File::Basename::dirname( File::Spec->rel2abs(__FILE__) ), File::Spec->updir, 'fixtures' );

sub new {
    my ( $class, %reply ) = @_;
    return bless { reply => \%reply, requests => [] }, $class;
}

sub get {
    my ( $self, $url, $opts ) = @_;
    push @{ $self->{requests} }, { url => $url, headers => { %{ $opts->{headers} || {} } } };
    die $self->{die} if $self->{die};
    my $r = $self->{reply};
    return {
        success => ( $r->{status} >= 200 && $r->{status} < 300 ) ? 1 : 0,
        url     => $url,
        status  => $r->{status},
        reason  => $r->{reason} || '',
        content => $r->{content},
        headers => {},
    };
}

sub last_request { $_[0]{requests}[-1] }

sub slurp {
    my ($name) = @_;
    open my $fh, '<:raw', File::Spec->catfile( $FIXTURES, "$name.json" ) or die "fixture $name: $!";
    local $/;
    return scalar <$fh>;
}

1;
