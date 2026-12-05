%% @doc Tests for the default mapping of Bolt records to Zotonic properties.
-module(import_bolt_map_tests).

-include_lib("eunit/include/eunit.hrl").
-include_lib("zotonic_core/include/zotonic.hrl").

% Shared with import_bolt3_tests.
-export([ setup/0 ]).

% Language lookups need the job queue that Zotonic starts.
map_test_() ->
    {setup, fun setup/0, [
        fun default_options/0,
        fun resource/0,
        fun props/0,
        fun status/0,
        fun publication_start_fallback/0,
        fun edges/0,
        fun helpers/0,
        fun plain_text/0,
        fun clean_html/0,
        fun url/0,
        fun image/0,
        fun file_url/0,
        fun embeds/0,
        fun video_url/0,
        fun default_media/0,
        fun paths/0,
        fun taxonomy_paths/0
    ]}.

setup() ->
    {ok, _} = application:ensure_all_started(jobs),
    {ok, _} = application:ensure_all_started(qdate),
    case jobs:queue_info(zotonic_singular_job) of
        undefined -> jobs:add_queue(zotonic_singular_job, [ {regulators, [ {counter, [ {limit, 1} ]} ]} ]);
        _ -> ok
    end.

field(Name, Values) ->
    #{ id => 1, name => Name, type => <<"text">>, sortorder => 0, values => Values, children => [] }.

content() ->
    #{
        id => 7,
        content_type => <<"pages">>,
        status => <<"published">>,
        author_id => 1,
        created_at => {{2021, 3, 21}, {17, 0, 0}},
        modified_at => undefined,
        published_at => {{2021, 7, 1}, {12, 0, 0}},
        depublished_at => undefined,
        fields => #{
            <<"heading">> => field(<<"heading">>, #{ <<"en">> => [ <<"About me">> ], <<"nl">> => [ <<"Over mij">> ] }),
            <<"teaser">> => field(<<"teaser">>, #{ <<"en">> => [ <<"<p>Hello &amp; welcome</p>">> ], <<"nl">> => [ <<"">> ] }),
            <<"content">> => field(<<"content">>, #{ <<"en">> => [ <<"<p>Body</p>">> ], <<"xx_YY">> => [ <<"?">> ] }),
            <<"rating">> => field(<<"rating">>, #{ <<"en">> => [ <<"75">> ] })
        },
        taxonomies => [ #{ id => 3, type => <<"categories">>, slug => <<"card-games">>, name => <<"Card games">>, sortorder => 0 } ],
        relations => [ 9, 8 ]
    }.

options() ->
    import_bolt_map:options(#{ timezone => <<"Europe/Amsterdam">>, categories => #{ <<"pages">> => <<"article">> } }).

default_options() ->
    ?assertMatch(#{ timezone := <<"UTC">>, default_locale := <<"en">>, categories := #{}, reimport_deleted := false },
                 import_bolt_map:options(#{})).

resource() ->
    ?assertEqual(#{ name => <<"bolt_pages_7">>, category => <<"article">> },
                 import_bolt_map:resource(content(), options())),
    ?assertEqual(#{ name => <<"bolt_pages_7">>, category => <<"text">> },
                 import_bolt_map:resource(content(), import_bolt_map:options(#{}))),
    ?assertEqual(#{ name => <<"bolt_categories_card_games">>, category => <<"keyword">> },
                 import_bolt_map:taxonomy_resource(hd(maps:get(taxonomies, content())), options())).

props() ->
    Props = import_bolt_map:props(content(), options()),
    ?assertEqual(#trans{ tr = [ {en, <<"About me">>}, {nl, <<"Over mij">>} ] }, maps:get(<<"title">>, Props)),
    % HTML removed and entities decoded; empty Dutch teaser left out
    ?assertEqual(#trans{ tr = [ {en, <<"Hello & welcome">>} ] }, maps:get(<<"summary">>, Props)),
    % Unknown locale left out
    ?assertEqual(#trans{ tr = [ {en, <<"<p>Body</p>">>} ] }, maps:get(<<"body">>, Props)),
    ?assertEqual([ en, nl ], maps:get(<<"language">>, Props)),
    ?assertEqual(true, maps:get(<<"is_published">>, Props)),
    ?assertEqual(false, maps:get(<<"is_protected">>, Props)),
    % Amsterdam summer time is UTC+2, winter time UTC+1
    ?assertEqual({{2021, 7, 1}, {10, 0, 0}}, maps:get(<<"publication_start">>, Props)),
    ?assertEqual({{2021, 3, 21}, {16, 0, 0}}, maps:get(<<"created">>, Props)),
    ?assertEqual({{2021, 3, 21}, {16, 0, 0}}, maps:get(<<"modified">>, Props)),
    ?assertNot(maps:is_key(<<"publication_end">>, Props)),
    ?assertNot(maps:is_key(<<"rating">>, Props)).

status() ->
    Props = fun(S) -> maps:get(<<"is_published">>, import_bolt_map:props((content())#{ status => S }, options())) end,
    ?assertEqual([ true, true, false, false ], [ Props(S) || S <- [ <<"published">>, <<"timed">>, <<"held">>, <<"draft">> ] ]).

publication_start_fallback() ->
    Props = import_bolt_map:props((content())#{ published_at => undefined }, import_bolt_map:options(#{})),
    ?assertEqual({{2021, 3, 21}, {17, 0, 0}}, maps:get(<<"publication_start">>, Props)).

edges() ->
    Names = #{ 9 => <<"bolt_pages_9">>, {taxonomy, 3} => <<"bolt_categories_card_games">> },
    ?assertEqual([ {<<"subject">>, <<"bolt_categories_card_games">>}, {<<"relation">>, <<"bolt_pages_9">>} ],
                 import_bolt_map:edges(content(), Names, options())).

helpers() ->
    Rating = import_bolt_map:field(<<"rating">>, content()),
    ?assertEqual(<<"75">>, import_bolt_map:value(Rating, options())),
    ?assertEqual(undefined, import_bolt_map:value(import_bolt_map:field(<<"nope">>, content()), options())),
    ?assertEqual(<<"x">>, import_bolt_map:unwrap([ <<"x">> ])),
    ?assertEqual(undefined, import_bolt_map:unwrap([])),
    ?assertEqual([ 1, 2 ], import_bolt_map:unwrap([ 1, 2 ])),
    ?assertEqual(#{ <<"media">> => 1 }, import_bolt_map:unwrap(#{ <<"media">> => 1 })),
    ?assertEqual(undefined, import_bolt_map:text(field(<<"t">>, #{ <<"en">> => [ <<"  ">> ] }), options())),
    ?assertEqual(#trans{ tr = [ {nl, <<"Hoi">>} ] }, import_bolt_map:text(field(<<"t">>, #{ <<"nl_NL">> => [ <<"Hoi">> ] }), options())).

plain_text() ->
    Text = (field(<<"designers">>, #{ <<"en">> => [ <<"J. Stegmaier &amp; A. Stone">> ] })),
    ?assertEqual(<<"J. Stegmaier & A. Stone">>, import_bolt_map:value(Text, options())),
    ?assertEqual(#trans{ tr = [ {en, <<"J. Stegmaier & A. Stone">>} ] }, import_bolt_map:text(Text, options())),
    % HTML fields are kept as they are
    Html = (field(<<"body">>, #{ <<"en">> => [ <<"<p>A &amp; B</p>">> ] }))#{ type => <<"redactor">> },
    ?assertEqual(#trans{ tr = [ {en, <<"<p>A &amp; B</p>">>} ] }, import_bolt_map:html(Html, options())).

clean_html() ->
    ?assertEqual(<<"<p>Hello world</p>\n<p>Next</p>">>,
                 import_bolt_map:clean_html(<<"<p><span style=\"font-size: 1em;\">Hello</span> world</p>\r\n<p> &nbsp;</p><p>Next</p>\n">>)),
    Empty = (field(<<"body">>, #{ <<"en">> => [ <<"<p></p>">> ], <<"nl">> => [ <<"<p>Hoi</p>">> ] }))#{ type => <<"redactor">> },
    ?assertEqual(#trans{ tr = [ {nl, <<"<p>Hoi</p>">>} ] }, import_bolt_map:html(Empty, options())).

url() ->
    Url = fun(V) -> import_bolt_map:url(field(<<"link">>, #{ <<"en">> => [ V ] }), options()) end,
    ?assertEqual(<<"https://example.com/?a=1&b=2">>, Url(<<" https://example.com/?a=1&amp;b=2 ">>)),
    ?assertEqual(<<"mailto:lotte@example.com">>, Url(<<"mailto:lotte@example.com">>)),
    ?assertEqual(undefined, Url(<<"javascript:alert(1)">>)),
    ?assertEqual(undefined, Url(<<"www.example.com">>)),
    ?assertEqual(undefined, Url(<<"">>)).

files_options() ->
    import_bolt_map:options(#{ files_url => <<"https://example.com/files/">> }).

file_url() ->
    ?assertEqual(<<"https://example.com/files/2022-10/opdracht-klas-2.pdf">>,
                 import_bolt_map:file_url(<<"2022-10/opdracht-klas-2.pdf">>, files_options())),
    ?assertEqual(undefined, import_bolt_map:file_url(<<"a b.pdf">>, files_options())),
    ?assertEqual(<<"https://example.com/files/a/B.PDF">>, import_bolt_map:file_url(<<"a/B.PDF">>, files_options())),
    % No files_url, unsafe paths, other file types
    ?assertEqual(undefined, import_bolt_map:file_url(<<"a.pdf">>, options())),
    ?assertEqual(undefined, import_bolt_map:file_url(<<"../secret.pdf">>, files_options())),
    ?assertEqual(undefined, import_bolt_map:file_url(<<"/etc/a.pdf">>, files_options())),
    ?assertEqual(undefined, import_bolt_map:file_url(<<"a/b.php">>, files_options())),
    ?assertEqual(undefined, import_bolt_map:file_url(<<"a.pdf.exe">>, files_options())),
    ?assertEqual(undefined, import_bolt_map:file_url(undefined, files_options())).

image_field(Filename) ->
    (field(<<"image">>, #{ <<"en">> => #{ <<"media">> => 32, <<"filename">> => Filename, <<"alt">> => <<>> } }))#{ type => <<"image">> }.

image() ->
    ?assertEqual(#{ url => <<"https://example.com/files/reviews/2021/03/photo-1.jpg">>,
                    filename => <<"reviews/2021/03/photo-1.jpg">>, media_id => 32 },
                 import_bolt_map:image(image_field(<<"reviews/2021/03/photo-1.jpg">>), files_options())),
    % No files_url: no images
    ?assertEqual(undefined, import_bolt_map:image(image_field(<<"a.jpg">>), options())),
    % Unsafe or non-image paths are refused
    ?assertEqual(undefined, import_bolt_map:image(image_field(<<"../secret.jpg">>), files_options())),
    ?assertEqual(undefined, import_bolt_map:image(image_field(<<"/etc/passwd">>), files_options())),
    ?assertEqual(undefined, import_bolt_map:image(image_field(<<"a/b.php">>), files_options())),
    ?assertEqual(undefined, import_bolt_map:image(image_field(<<"a b.jpg">>), files_options())),
    ?assertEqual(undefined, import_bolt_map:image(undefined, files_options())).

embeds() ->
    Embed = fun(Values) -> (field(<<"video">>, Values))#{ type => <<"embed">> } end,
    Same = Embed(#{ <<"en">> => #{ <<"url">> => <<"https://youtu.be/abcdefABC12">> },
                    <<"nl">> => #{ <<"url">> => <<"https://www.youtube.com/watch?v=abcdefABC12">> } }),
    ?assertEqual([ {<<"https://www.youtube.com/watch?v=abcdefABC12">>, [ en, nl ]} ], import_bolt_map:embeds(Same, options())),
    PerLang = Embed(#{ <<"en">> => #{ <<"url">> => <<"https://www.youtube.com/watch?v=enenenenEN1">> },
                       <<"nl">> => #{ <<"url">> => <<"https://www.youtube.com/watch?v=nlnlnlnlNL1">> },
                       <<"de">> => #{ <<"url">> => <<"https://evil.example.com/watch?v=x">> } }),
    ?assertEqual([ {<<"https://www.youtube.com/watch?v=enenenenEN1">>, [ en ]},
                   {<<"https://www.youtube.com/watch?v=nlnlnlnlNL1">>, [ nl ]} ],
                 import_bolt_map:embeds(PerLang, options())),
    ?assertEqual([], import_bolt_map:embeds(Embed(#{ <<"en">> => [] }), options())).

video_url() ->
    ?assertEqual(<<"https://www.youtube.com/watch?v=Kc-wqvvZC8I&t=1958">>,
                 import_bolt_map:video_url(<<"https://www.youtube.com/watch?v=Kc-wqvvZC8I&t=1958">>)),
    ?assertEqual(<<"https://www.youtube.com/watch?v=abcdefABC12">>,
                 import_bolt_map:video_url(<<"https://m.youtube.com/watch?v=abcdefABC12&feature=share&t=x">>)),
    ?assertEqual(<<"https://vimeo.com/123456">>, import_bolt_map:video_url(<<"https://vimeo.com/123456">>)),
    ?assertEqual(undefined, import_bolt_map:video_url(<<"https://www.youtube.com/watch?v=bad\"id">>)),
    ?assertEqual(undefined, import_bolt_map:video_url(<<"javascript:alert(1)">>)),
    ?assertEqual(undefined, import_bolt_map:video_url(<<"https://example.com/watch?v=abcdefABC12">>)).

default_media() ->
    Content = (content())#{ fields => #{ <<"image">> => image_field(<<"pages/a.jpg">>) } },
    ?assertEqual([ #{
        name => <<"bolt_media_32">>,
        category => <<"image">>,
        predicate => <<"depiction">>,
        source => {image, <<"https://example.com/files/pages/a.jpg">>},
        props => #{ <<"title">> => <<"About">> }
    } ], import_bolt_map:media(Content, <<"About">>, files_options())),
    ?assertEqual([], import_bolt_map:media(Content, <<"About">>, options())).

with_slug(Slug) ->
    C = content(),
    C#{ fields => (maps:get(fields, C))#{ <<"slug">> => field(<<"slug">>, #{ <<"en">> => [ Slug ] }) } }.

paths() ->
    Opts = import_bolt_map:options(#{ singular_slugs => #{ <<"pages">> => <<"page">> }, viewless => [ <<"quotes">> ] }),
    ?assertEqual([ <<"/page/about">>, <<"/pages/about">> ], import_bolt_map:paths(with_slug(<<"about">>), Opts)),
    % Without singular slug only the content type
    ?assertEqual([ <<"/pages/about">> ], import_bolt_map:paths(with_slug(<<"about">>), import_bolt_map:options(#{}))),
    % No slug: the content type path (Bolt's `/linktree/')
    ?assertEqual([ <<"/page">>, <<"/pages">> ], import_bolt_map:paths(with_slug(<<>>), Opts)),
    ?assertEqual([ <<"/page">>, <<"/pages">> ], import_bolt_map:paths(content(), Opts)),
    % Viewless content types have no pages
    ?assertEqual([], import_bolt_map:paths((with_slug(<<"q">>))#{ content_type => <<"quotes">> }, Opts)),
    % Slugs that need encoding or could break a line are left out
    ?assertEqual([], import_bolt_map:paths(with_slug(<<"café"/utf8>>), Opts)),
    ?assertEqual([], import_bolt_map:paths(with_slug(<<"a\n/b">>), Opts)),
    ?assertEqual([], import_bolt_map:paths(with_slug(<<"about\n">>), Opts)),
    ?assertEqual([], import_bolt_map:paths(with_slug(<<"..">>), Opts)),
    % The default props include them
    #{ <<"alternative_uris">> := Uris } = import_bolt_map:props(with_slug(<<"about">>), Opts),
    ?assertEqual(<<"/page/about\n/pages/about">>, Uris),
    ?assertNot(maps:is_key(<<"alternative_uris">>, import_bolt_map:props((with_slug(<<"q">>))#{ content_type => <<"quotes">> }, Opts))).

taxonomy_paths() ->
    Opts = import_bolt_map:options(#{ singular_slugs => #{ <<"categories">> => <<"category">> } }),
    [ T ] = maps:get(taxonomies, content()),
    ?assertEqual([ <<"/categories/card-games">>, <<"/category/card-games">> ], import_bolt_map:taxonomy_paths(T, Opts)),
    ?assertEqual([], import_bolt_map:taxonomy_paths(T#{ slug => <<>> }, Opts)),
    ?assertEqual(undefined, import_bolt_map:alternative_uris([])),
    ?assertEqual(<<"/a\n/b">>, import_bolt_map:alternative_uris([ <<"/b">>, <<"/a">>, <<"/b">> ])).
