use strict;
use warnings;
use Test::More;

# Author test: run with  prove -l xt
eval { require Test::Pod; Test::Pod->import; 1 } or plan skip_all => 'Test::Pod needed';
all_pod_files_ok();
