%% @doc Tests of the oEmbed metadata of videos.
-module(import_bolt_oembed_tests).

-include_lib("eunit/include/eunit.hrl").
-include_lib("zotonic_stdlib/include/z_url_metadata.hrl").

oembed_url_test() ->
    ?assertEqual(<<"https://vimeo.com/api/oembed.json?url=https%3A%2F%2Fvimeo.com%2F942272014">>,
                 import_bolt_oembed:oembed_url(<<"https://vimeo.com/942272014">>)),
    ?assertEqual(<<"https://www.youtube.com/oembed?format=json&url=https%3A%2F%2Fwww.youtube.com%2Fwatch%3Fv%3Dabc123def45">>,
                 import_bolt_oembed:oembed_url(<<"https://www.youtube.com/watch?v=abc123def45">>)),
    ?assertEqual(undefined, import_bolt_oembed:oembed_url(<<"https://example.com/video">>)).

to_metadata_test() ->
    Url = <<"https://vimeo.com/942272014">>,
    {ok, MD} = import_bolt_oembed:to_metadata(Url, #{
        <<"width">> => 426, <<"height">> => 240, <<"title">> => <<"Trailer">>
    }),
    ?assertEqual(Url, z_url_metadata:p(url, MD)),
    ?assertEqual(<<"426">>, z_url_metadata:p(<<"og:video:width">>, MD)),
    ?assertEqual(<<"240">>, z_url_metadata:p(<<"og:video:height">>, MD)),
    ?assertEqual(<<"Trailer">>, z_url_metadata:p(title, MD)),
    ?assertEqual({error, oembed}, import_bolt_oembed:to_metadata(Url, #{ <<"title">> => <<"Privé">> })).
