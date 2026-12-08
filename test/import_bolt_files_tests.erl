%% @doc Tests of the files linked from texts.
-module(import_bolt_files_tests).

-include_lib("eunit/include/eunit.hrl").
-include_lib("zotonic_core/include/zotonic.hrl").

-define(OPTS, #{ files_url => <<"https://old.example.com/files/">>,
                 site_hosts => [ <<"www.example.com">> ] }).

links_test() ->
    Pdf = import_bolt_files:media_name(<<"2024-03/flyer.pdf">>),
    Mp3 = import_bolt_files:media_name(<<"Zus van broer/otis.mp3">>),
    Props = #{
        <<"title">> => <<"href=\"/files/2024-03/flyer.pdf\"">>,
        <<"body">> => #trans{ tr = [ {nl,
            <<"<p>Zie <a href=\"/files/2024-03/flyer.pdf?9acab294ab\">hier</a>, ",
              "<a href=\"https://www.example.com/files/2024-03/flyer.pdf\">nog eens</a>, ",
              "<a href=\"/files/Zus%20van%20broer/otis.mp3?a9\">Otis</a>, ",
              "<a href=\"https://elders.example.com/files/x.pdf\">elders</a>, ",
              "<a href=\"/files/../etc/passwd.pdf\">fout</a>, ",
              "<img src=\"/files/logo.svg\"></p>">>} ] },
        <<"reactions">> => [ #{ <<"body">> => <<"<a href=\"/files/2024-03/flyer.pdf\">pdf</a>">> } ]
    },
    {Props1, Media} = import_bolt_files:links(Props, ?OPTS),
    ?assertEqual(<<"href=\"/files/2024-03/flyer.pdf\"">>, maps:get(<<"title">>, Props1)),
    #trans{ tr = [ {nl, Body} ] } = maps:get(<<"body">>, Props1),
    ?assertEqual(
        <<"<p>Zie <a href=\"/media/inline/id/", Pdf/binary, "\">hier</a>, ",
          "<a href=\"/media/inline/id/", Pdf/binary, "\">nog eens</a>, ",
          "<a href=\"/media/inline/id/", Mp3/binary, "\">Otis</a>, ",
          "<a href=\"https://elders.example.com/files/x.pdf\">elders</a>, ",
          "<a href=\"/files/../etc/passwd.pdf\">fout</a>, ",
          "<img src=\"/files/logo.svg\"></p>">>,
        Body),
    ?assertEqual([ #{ <<"body">> => <<"<a href=\"/media/inline/id/", Pdf/binary, "\">pdf</a>">> } ],
                 maps:get(<<"reactions">>, Props1)),
    ?assertEqual(lists:sort([
        #{ name => Pdf, category => document, source => {file, <<"https://old.example.com/files/2024-03/flyer.pdf">>},
           props => #{ <<"title">> => <<"flyer.pdf">> } },
        #{ name => Mp3, category => audio, source => {file, <<"https://old.example.com/files/Zus%20van%20broer/otis.mp3">>},
           props => #{ <<"title">> => <<"otis.mp3">> } }
    ]), lists:sort(Media)).

no_files_url_test() ->
    Props = #{ <<"body">> => <<"<a href=\"/files/a.pdf\">a</a>">> },
    ?assertEqual({Props, []}, import_bolt_files:links(Props, #{ files_url => undefined })).

is_allowed_mime_test() ->
    ?assert(import_bolt_files:is_allowed_mime(<<"application/pdf">>)),
    ?assert(import_bolt_files:is_allowed_mime(<<"audio/mpeg">>)),
    ?assert(import_bolt_files:is_allowed_mime(<<"application/vnd.openxmlformats-officedocument.presentationml.presentation">>)),
    ?assertNot(import_bolt_files:is_allowed_mime(<<"image/svg+xml">>)),
    ?assertNot(import_bolt_files:is_allowed_mime(<<"text/html">>)),
    ?assertNot(import_bolt_files:is_allowed_mime(undefined)).
