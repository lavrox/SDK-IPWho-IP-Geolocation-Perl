use strict;
use warnings;
use Test::More tests => 4;

use_ok('WebService::IPWho');
use_ok('WebService::IPWho::Result');
use_ok('WebService::IPWho::Error');
is( $WebService::IPWho::VERSION, '0.01', 'version' );
