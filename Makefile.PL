use strict;
use warnings;
use 5.014;
use ExtUtils::MakeMaker 6.64;

WriteMakefile(
    NAME             => 'WebService::IPWho',
    VERSION_FROM     => 'lib/WebService/IPWho.pm',
    ABSTRACT_FROM    => 'lib/WebService/IPWho.pm',
    AUTHOR           => 'IPWho Contributors',
    LICENSE          => 'mit',
    MIN_PERL_VERSION => '5.014',
    CONFIGURE_REQUIRES => { 'ExtUtils::MakeMaker' => '6.64' },
    PREREQ_PM        => {
        'HTTP::Tiny'       => '0.058',
        'JSON::PP'         => '2.27300',
        'IO::Socket::SSL'  => '1.56',    # HTTP::Tiny needs these two for https://
        'Net::SSLeay'      => '1.49',
    },
    TEST_REQUIRES => {
        'Test::More'     => '0.98',
        'IO::Socket::INET' => 0,
        'Scalar::Util'   => 0,
        'FindBin'        => 0,
        'Data::Dumper'   => 0,
    },
    META_MERGE => {
        'meta-spec' => { version => 2 },
        resources   => {
            homepage   => 'https://www.ipwho.org',
            bugtracker => { web => 'https://github.com/lavrox/SDK-IPWho-IP-Geolocation-Perl/issues' },
            repository => {
                type => 'git',
                url  => 'https://github.com/lavrox/SDK-IPWho-IP-Geolocation-Perl.git',
                web  => 'https://github.com/lavrox/SDK-IPWho-IP-Geolocation-Perl',
            },
        },
    },
    test  => { TESTS => 't/*.t' },
    clean => { FILES => 'WebService-IPWho-*' },
);
