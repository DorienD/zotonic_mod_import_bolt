%% @author Dorien
%% @copyright 2026 Dorien
%% @doc Default mapping of Bolt content records (see `import_bolt_content')
%% to Zotonic resource properties and edges, and helpers that site mappings
%% can use for their own fields.
%%
%% Standard fields that are mapped:
%%
%% <ul>
%%   <li>`title' (or `heading') to `title'</li>
%%   <li>`teaser' (or `introduction'), as plain text, to `summary'</li>
%%   <li>`body' (or `content'), cleaned with `clean_html/1', to `body'</li>
%%   <li>status to `is_published'; `published_at' and `depublished_at' to
%%       `publication_start' and `publication_end'; `created_at' and
%%       `modified_at' to `created' and `modified'</li>
%%   <li>the locales with a title, body or summary to `language'</li>
%%   <li>taxonomy terms to `subject' edges, relations to `relation' edges</li>
%%   <li>the old Bolt paths (`/<contenttype>/<slug>') to `alternative_uris',
%%       which `mod_alternative_uris' redirects to the new page</li>
%% </ul>
%%
%% Images, embeds, collections and other fields are left to the site mapping.
%% @end

%% Copyright 2026 Dorien
%%
%% Licensed under the Apache License, Version 2.0 (the "License");
%% you may not use this file except in compliance with the License.
%% You may obtain a copy of the License at
%%
%%     http://www.apache.org/licenses/LICENSE-2.0
%%
%% Unless required by applicable law or agreed to in writing, software
%% distributed under the License is distributed on an "AS IS" BASIS,
%% WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
%% See the License for the specific language governing permissions and
%% limitations under the License.

-module(import_bolt_map).

-export([
    options/1,
    resource/2,
    taxonomy_resource/2,
    taxonomy_props/2,
    props/2,
    edges/3,
    media/3,
    paths/2,
    taxonomy_paths/2,
    alternative_uris/1,

    field/2,
    text/2,
    html_text/2,
    html/2,
    value/2,
    url/2,
    clean_html/1,
    image/2,
    file_url/2,
    embeds/2,
    video_url/1,
    encode_path/1,
    bolt3_key/1,
    unwrap/1,
    language/1,
    datetime/2
]).

-export_type([
    options/0,
    media_spec/0
]).

-include_lib("zotonic_core/include/zotonic.hrl").

-type options() :: #{
    timezone := binary(),
    default_locale := binary(),
    categories := #{ binary() => binary() | atom() },
    reimport_deleted := boolean(),
    files_url := binary() | undefined,
    site_hosts := [ binary() ],
    keep_image_location := boolean(),
    download_pause := non_neg_integer(),
    max_download_failures := non_neg_integer(),
    singular_slugs := #{ binary() => binary() },
    viewless := [ binary() ],
    prefix => binary()
}.

%% A media item to import and link from the item: an image file from Bolt's
%% `files' folder or a video URL (YouTube, Vimeo).
-type media_spec() :: #{
    name := binary(),
    category := binary() | atom(),
    predicate => binary() | atom(),
    source := {image, binary()} | {video, binary()} | {document, binary()} | {file, binary()},
    props := map(),
    update_existing => boolean()
}.

-define(TITLE_FIELDS, [ <<"title">>, <<"heading">> ]).
-define(SUMMARY_FIELDS, [ <<"teaser">>, <<"introduction">> ]).
-define(BODY_FIELDS, [ <<"body">>, <<"content">> ]).

%% @doc Complete the import options with their defaults:
%%
%% <ul>
%%   <li>`timezone' of the Bolt site's dates, default `<<"UTC">>'</li>
%%   <li>`default_locale' of Bolt, used for fields that are not translated,
%%       default `<<"en">>'</li>
%%   <li>`categories': Bolt content type to Zotonic category, default `text'</li>
%%   <li>`reimport_deleted': import items again that were deleted in Zotonic,
%%       default `false'</li>
%%   <li>`files_url': base URL of Bolt's `files' folder, for example
%%       `<<"https://example.com/files/">>'. Images are only imported when
%%       it is set.</li>
%%   <li>`keep_image_location': keep the GPS position that mod_media_exif
%%       reads from photos, default `false' (removed)</li>
%%   <li>`singular_slugs': the singular slug of Bolt content types and
%%       taxonomies, for example `#{<<"reviews">> => <<"review">>}', from
%%       Bolt's `contenttypes.yaml' and `taxonomy.yaml'. Bolt serves items at
%%       both slugs; without a singular slug only the plural one is
%%       redirected. Default `#{}'.</li>
%%   <li>`viewless': content types without pages in Bolt (`viewless: true'),
%%       which get no old paths. Default `[]'.</li>
%%   <li>`prefix': the Bolt table prefix, default `<<"bolt_">>'</li>
%% </ul>
-spec options(Options) -> options()
    when
        Options :: map().
options(Options) ->
    maps:merge(
        #{
            timezone => <<"UTC">>,
            default_locale => <<"en">>,
            categories => #{},
            reimport_deleted => false,
            files_url => undefined,
            site_hosts => [],
            keep_image_location => false,
            download_pause => 0,
            max_download_failures => 5,
            singular_slugs => #{},
            viewless => []
        },
        Options).

%% @doc Default resource name and category of a content item. The name is
%% `bolt_<contenttype>_<id>'.
-spec resource(Content, Options) -> #{ name := binary(), category := binary() | atom() }
    when
        Content :: import_bolt_content:content(),
        Options :: options().
resource(#{ id := Id, content_type := Type }, #{ categories := Categories }) ->
    #{
        name => z_string:to_name(<<"bolt_", Type/binary, "_", (integer_to_binary(Id))/binary>>),
        category => maps:get(Type, Categories, <<"text">>)
    }.

%% @doc Default resource of a taxonomy term: a keyword named
%% `bolt_<type>_<slug>'.
-spec taxonomy_resource(Taxonomy, Options) -> #{ name := binary(), category := binary() | atom() }
    when
        Taxonomy :: import_bolt_content:taxonomy(),
        Options :: options().
taxonomy_resource(#{ type := Type, slug := Slug }, _Options) ->
    #{
        name => z_string:to_name(<<"bolt_", Type/binary, "_", Slug/binary>>),
        category => <<"keyword">>
    }.

%% @doc Properties of a taxonomy term resource. Bolt term names are not
%% translated; they are stored in the default locale.
-spec taxonomy_props(Taxonomy, Options) -> map()
    when
        Taxonomy :: import_bolt_content:taxonomy(),
        Options :: options().
taxonomy_props(#{ name := Name }, #{ default_locale := Locale }) ->
    Title = case to_language(Locale) of
        {ok, Lang} -> #trans{ tr = [ {Lang, Name} ] };
        error -> Name
    end,
    #{
        <<"title">> => Title,
        <<"is_published">> => true,
        <<"is_protected">> => false
    }.

%% @doc Default properties of a content item.
-spec props(Content, Options) -> map()
    when
        Content :: import_bolt_content:content(),
        Options :: options().
props(#{ fields := Fields } = Content, #{ timezone := Tz } = Options) ->
    Title = text(first_field(?TITLE_FIELDS, Fields), Options),
    Summary = html_text(first_field(?SUMMARY_FIELDS, Fields), Options),
    Body = html(first_field(?BODY_FIELDS, Fields), Options),
    Created = datetime(maps:get(created_at, Content), Tz),
    Modified = datetime(maps:get(modified_at, Content), Tz),
    Published = datetime(maps:get(published_at, Content), Tz),
    Props = #{
        <<"title">> => Title,
        <<"summary">> => Summary,
        <<"body">> => Body,
        <<"language">> => language([ Title, Summary, Body ]),
        <<"is_published">> => is_published(maps:get(status, Content)),
        <<"publication_start">> => first_defined([ Published, Created ]),
        <<"publication_end">> => datetime(maps:get(depublished_at, Content), Tz),
        <<"created">> => Created,
        <<"modified">> => first_defined([ Modified, Created ]),
        <<"is_protected">> => false,
        <<"alternative_uris">> => alternative_uris(paths(Content, Options))
    },
    maps:filter(fun(_K, V) -> V =/= undefined andalso V =/= [] end, Props).

%% @doc Default edges of a content item: `subject' to its taxonomy terms and
%% `relation' to related items. `Names' maps the `key' of Bolt content items
%% (the id, or `{ContentType, Id}' for Bolt 3) and taxonomy ids (as
%% `{taxonomy, Id}') to resource names; unknown ones are left out.
-spec edges(Content, Names, Options) -> [ {binary(), binary()} ]
    when
        Content :: import_bolt_content:content(),
        Names :: #{ import_bolt_content:key() | {taxonomy, integer()} => binary() },
        Options :: options().
edges(#{ taxonomies := Taxonomies, relations := Relations }, Names, _Options) ->
    Subjects = [ {<<"subject">>, N} || #{ id := TId } <- Taxonomies, {ok, N} <- [ maps:find({taxonomy, TId}, Names) ] ],
    Related = [ {<<"relation">>, N} || To <- Relations, {ok, N} <- [ maps:find(To, Names) ] ],
    lists:usort(Subjects) ++ Related.


%% @doc Default media of a content item: the `image' field as `depiction',
%% named `bolt_media_<id>' after Bolt's media id. `Title' is the title of
%% the media resource.
-spec media(Content, Title, Options) -> [ media_spec() ]
    when
        Content :: import_bolt_content:content(),
        Title :: term(),
        Options :: options().
media(Content, Title, Options) ->
    case image(field(<<"image">>, Content), Options) of
        #{ url := Url, media_id := MediaId } ->
            [ #{
                name => <<"bolt_media_", (integer_to_binary(MediaId))/binary>>,
                category => <<"image">>,
                predicate => <<"depiction">>,
                source => {image, Url},
                props => #{ <<"title">> => Title }
            } ];
        _ ->
            []
    end.

%% @doc The paths of a content item on the Bolt site, without language
%% prefix: `/<contenttype>/<slug>' with the plural and the singular slug of
%% the content type. An item without slug gets `/<contenttype>' (Bolt's
%% `/<contenttype>/', Zotonic drops the trailing slash). Bolt also served
%% these paths with `/<locale>' in front; Zotonic removes the language
%% prefix before it looks up an old path, so one path covers all languages.
%% Viewless content types and slugs with other characters than letters,
%% digits, `-', `_', `.' and `~' give no paths.
-spec paths(Content, Options) -> [ binary() ]
    when
        Content :: import_bolt_content:content(),
        Options :: options().
paths(#{ content_type := Type } = Content, #{ viewless := Viewless } = Options) ->
    case lists:member(Type, Viewless) of
        true ->
            [];
        false ->
            Slug = case value(field(<<"slug">>, Content), Options) of
                S when is_binary(S) -> S;
                _ -> <<>>
            end,
            type_paths(Type, Slug, Options)
    end.

%% @doc The paths of a taxonomy term on the Bolt site:
%% `/<taxonomy>/<slug>', with the plural and the singular slug of the
%% taxonomy. See `paths/2'.
-spec taxonomy_paths(Taxonomy, Options) -> [ binary() ]
    when
        Taxonomy :: import_bolt_content:taxonomy(),
        Options :: options().
taxonomy_paths(#{ type := Type, slug := Slug }, Options) when Slug =/= <<>> ->
    type_paths(Type, Slug, Options);
taxonomy_paths(_Taxonomy, _Options) ->
    [].

%% @doc The value of the `alternative_uris' property: one path per line,
%% sorted, or `undefined' without paths.
-spec alternative_uris(Paths) -> binary() | undefined
    when
        Paths :: [ binary() ].
alternative_uris([]) ->
    undefined;
alternative_uris(Paths) ->
    iolist_to_binary(lists:join(<<"\n">>, lists:usort(Paths))).


%% Helpers for site mappings

%% @doc The key of a Bolt 3 content item from a reference as Bolt 3 stores
%% it in select fields: `<<"nieuws/49">>' gives `{<<"nieuws">>, 49}', the
%% key used in the `names' map. Other values give `undefined'.
-spec bolt3_key(Ref) -> {binary(), integer()} | undefined
    when
        Ref :: term().
bolt3_key(Ref) when is_binary(Ref) ->
    case binary:split(Ref, <<"/">>) of
        [ Type, Id ] when Type =/= <<>> ->
            case re:run(Id, <<"^[0-9]{1,15}\\z">>) of
                {match, _} -> {Type, binary_to_integer(Id)};
                nomatch -> undefined
            end;
        _ ->
            undefined
    end;
bolt3_key(_) ->
    undefined.

%% @doc The top-level field with this name, or `undefined'.
-spec field(Name, Content) -> import_bolt_content:field() | undefined
    when
        Name :: binary(),
        Content :: import_bolt_content:content().
field(Name, #{ fields := Fields }) ->
    maps:get(Name, Fields, undefined).

%% @doc A translated text from a field: a `#trans{}' with the trimmed,
%% non-empty values of the known languages, or `undefined'. Values of Bolt's
%% plain text fields are unescaped (Bolt stores `&' as `&amp;').
-spec text(Field, Options) -> #trans{} | undefined
    when
        Field :: import_bolt_content:field() | undefined,
        Options :: options().
text(undefined, _Options) ->
    undefined;
text(#{ values := Values } = Field, _Options) ->
    Tr = lists:filtermap(
        fun({Locale, V}) ->
            case {to_language(Locale), plain_text(Field, unwrap(V))} of
                {{ok, Lang}, Text} when is_binary(Text) ->
                    case z_string:trim(Text) of
                        <<>> -> false;
                        Trimmed -> {true, {Lang, Trimmed}}
                    end;
                _ ->
                    false
            end
        end,
        lists:sort(maps:to_list(Values))),
    case Tr of
        [] -> undefined;
        _ -> #trans{ tr = Tr }
    end.

%% @doc Like `text/2', with the HTML removed: for plain text properties
%% such as `summary'.
-spec html_text(Field, Options) -> #trans{} | undefined
    when
        Field :: import_bolt_content:field() | undefined,
        Options :: options().
html_text(Field, Options) ->
    case text(Field, Options) of
        undefined ->
            undefined;
        #trans{ tr = Tr } ->
            Tr1 = lists:filtermap(
                fun({Lang, Html}) ->
                    Text = z_string:trim(z_html:unescape(z_html:strip(Html))),
                    case Text of
                        <<>> -> false;
                        _ -> {true, {Lang, Text}}
                    end
                end,
                Tr),
            case Tr1 of
                [] -> undefined;
                _ -> #trans{ tr = Tr1 }
            end
    end.

%% @doc Like `text/2' for HTML fields: the HTML is cleaned with
%% `clean_html/1'. Translations that are empty after cleaning are left out.
-spec html(Field, Options) -> #trans{} | undefined
    when
        Field :: import_bolt_content:field() | undefined,
        Options :: options().
html(Field, Options) ->
    case text(Field, Options) of
        undefined ->
            undefined;
        #trans{ tr = Tr } ->
            Cleaned = [ {Lang, clean_html(Html)} || {Lang, Html} <- Tr ],
            case [ {Lang, H} || {Lang, H} <- Cleaned, H =/= <<>> ] of
                [] -> undefined;
                Tr1 -> #trans{ tr = Tr1 }
            end
    end.

%% @doc Remove what Bolt's Redactor editor leaves behind: `<span style>'
%% wrappers (their content is kept), empty paragraphs and Windows line
%% endings. The HTML is sanitized again when it is saved.
-spec clean_html(Html) -> binary()
    when
        Html :: binary().
clean_html(Html) ->
    H1 = binary:replace(Html, <<"\r\n">>, <<"\n">>, [ global ]),
    H2 = re:replace(H1, <<"<span style=\"[^\"]*\">(.*?)</span>">>, <<"\\1">>,
                    [ global, dotall, unicode, { return, binary } ]),
    H3 = re:replace(H2, <<"<p>(\\s|&nbsp;)*</p>">>, <<>>, [ global, unicode, { return, binary } ]),
    z_string:trim(H3).

%% @doc A link from a field that is not translated. Bolt stored some links
%% HTML-escaped. Only `http', `https' and `mailto' links are returned.
-spec url(Field, Options) -> binary() | undefined
    when
        Field :: import_bolt_content:field() | undefined,
        Options :: options().
url(Field, Options) ->
    case value(Field, Options) of
        V when is_binary(V) ->
            Url = z_string:trim(z_html:unescape(V)),
            case uri_string:parse(Url) of
                #{ scheme := Scheme } ->
                    case z_string:to_lower(Scheme) of
                        <<"http">> -> Url;
                        <<"https">> -> Url;
                        <<"mailto">> -> Url;
                        _ -> undefined
                    end;
                _ ->
                    undefined
            end;
        _ ->
            undefined
    end.

%% @doc The value of a field that is not translated: the value in the default
%% locale (or else any locale), unwrapped. Values of plain text fields are
%% unescaped, as in `text/2'.
-spec value(Field, Options) -> term()
    when
        Field :: import_bolt_content:field() | undefined,
        Options :: options().
value(undefined, _Options) ->
    undefined;
value(#{ values := Values } = Field, #{ default_locale := Locale }) ->
    case maps:find(Locale, Values) of
        {ok, V} -> plain_text(Field, unwrap(V));
        error ->
            case lists:sort(maps:to_list(Values)) of
                [ {_, V} | _ ] -> plain_text(Field, unwrap(V));
                [] -> undefined
            end
    end.

%% Bolt stores the values of its plain text fields (`text', `textarea')
%% HTML-escaped, for example `&amp;' for `&'. Zotonic escapes texts when
%% they are saved, so unescape them here. HTML fields are kept as they are.
plain_text(#{ escaped := false }, V) ->
    V;
plain_text(#{ type := Type }, V) when is_binary(V), (Type =:= <<"text">> orelse Type =:= <<"textarea">>) ->
    z_html:unescape(V);
plain_text(_Field, V) ->
    V.

%% @doc The image of an `image' field: its URL in Bolt's `files' folder
%% (option `files_url'), Bolt media id and file name. Bolt image fields are
%% not translated. Returns `undefined' without `files_url', without an
%% image, or when the file name is not a plain relative path to an image.
-spec image(Field, Options) -> #{ url := binary(), filename := binary(), media_id := integer() } | undefined
    when
        Field :: import_bolt_content:field() | undefined,
        Options :: options().
image(_Field, #{ files_url := undefined }) ->
    undefined;
image(#{ values := Values }, #{ files_url := FilesUrl, default_locale := Locale }) ->
    Value = case maps:find(Locale, Values) of
        {ok, V} -> V;
        error -> first_value(Values)
    end,
    case image_file(unwrap(Value)) of
        {Filename, Image} ->
            case is_image_path(Filename) of
                true ->
                    Path = encode_path(Filename),
                    MediaId = case maps:get(<<"media">>, Image, undefined) of
                        Id when is_integer(Id) -> Id;
                        _ -> erlang:phash2(Filename)
                    end,
                    #{ url => <<FilesUrl/binary, Path/binary>>, filename => Filename, media_id => MediaId };
                false ->
                    undefined
            end;
        _ ->
            undefined
    end;
image(_Field, _Options) ->
    undefined.

%% @doc The URL in Bolt's `files' folder (option `files_url') of a file
%% name from a `file' or `filelist' field, for a `{document, Url}' media
%% source. Only PDF files with a plain relative path are accepted; the import
%% also checks that the download is a PDF. Returns `undefined' otherwise.
-spec file_url(Filename, Options) -> binary() | undefined
    when
        Filename :: term(),
        Options :: options().
file_url(_Filename, #{ files_url := undefined }) ->
    undefined;
file_url(Filename, #{ files_url := FilesUrl }) when is_binary(Filename) ->
    case is_document_path(Filename) of
        true -> <<FilesUrl/binary, (encode_path(Filename))/binary>>;
        false -> undefined
    end;
file_url(_Filename, _Options) ->
    undefined.

%% Bolt 4 and 5 store `filename' (and the `media' id), Bolt 3 `file'.
image_file(#{ <<"filename">> := Filename } = Image) when is_binary(Filename) -> {Filename, Image};
image_file(#{ <<"file">> := Filename } = Image) when is_binary(Filename) -> {Filename, Image};
image_file(_) -> undefined.

%% @doc The videos of an `embed' field, as `{Url, Languages}'. Locales with
%% the same video share one entry. Only YouTube and Vimeo videos are
%% returned, as a canonical URL (see `video_url/1'); Bolt's embed HTML is
%% never used.
-spec embeds(Field, Options) -> [ {binary(), [ atom() ]} ]
    when
        Field :: import_bolt_content:field() | undefined,
        Options :: options().
embeds(undefined, _Options) ->
    [];
embeds(#{ values := Values }, _Options) ->
    Urls = lists:filtermap(
        fun({Locale, V}) ->
            case {to_language(Locale), unwrap(V)} of
                {{ok, Lang}, #{ <<"url">> := Url }} when is_binary(Url) ->
                    case video_url(Url) of
                        undefined -> false;
                        Canonical -> {true, {Canonical, Lang}}
                    end;
                _ ->
                    false
            end
        end,
        lists:sort(maps:to_list(Values))),
    Distinct = lists:usort([ U || {U, _} <- Urls ]),
    [ {U, [ L || {U1, L} <- Urls, U1 =:= U ]} || U <- Distinct ].

%% @doc A canonical YouTube (`https://www.youtube.com/watch?v=...', with
%% start time) or Vimeo (`https://vimeo.com/<id>') URL, or `undefined' for
%% anything else.
-spec video_url(Url) -> binary() | undefined
    when
        Url :: binary().
video_url(Url) ->
    case uri_string:parse(z_string:trim(Url)) of
        #{ scheme := Scheme, host := Host } = U when Scheme =:= <<"https">>; Scheme =:= <<"http">> ->
            Query = case maps:get(query, U, <<>>) of
                Q when is_binary(Q) -> maps:from_list([ {K, V} || {K, V} <- uri_string:dissect_query(Q), is_binary(V) ]);
                _ -> #{}
            end,
            Path = maps:get(path, U, <<>>),
            video_url(z_string:to_lower(Host), Path, Query);
        _ ->
            undefined
    end.

video_url(Host, _Path, Query) when Host =:= <<"www.youtube.com">>; Host =:= <<"youtube.com">>; Host =:= <<"m.youtube.com">> ->
    youtube_url(maps:get(<<"v">>, Query, undefined), Query);
video_url(<<"youtu.be">>, <<"/", Id/binary>>, Query) ->
    youtube_url(Id, Query);
video_url(Host, <<"/", Id/binary>>, _Query) when Host =:= <<"vimeo.com">>; Host =:= <<"www.vimeo.com">> ->
    case re:run(Id, <<"^[0-9]{1,15}\\z">>) of
        {match, _} -> <<"https://vimeo.com/", Id/binary>>;
        nomatch -> undefined
    end;
video_url(_Host, _Path, _Query) ->
    undefined.

youtube_url(Id, Query) when is_binary(Id) ->
    case re:run(Id, <<"^[A-Za-z0-9_-]{6,20}\\z">>) of
        {match, _} ->
            Start = case maps:get(<<"t">>, Query, maps:get(<<"start">>, Query, undefined)) of
                T when is_binary(T) ->
                    case re:run(T, <<"^[0-9]+\\z">>) of
                        {match, _} -> <<"&t=", T/binary>>;
                        nomatch -> <<>>
                    end;
                _ ->
                    <<>>
            end,
            <<"https://www.youtube.com/watch?v=", Id/binary, Start/binary>>;
        nomatch ->
            undefined
    end;
youtube_url(_Id, _Query) ->
    undefined.

%% @doc Bolt stores most values in a list. A list with one element gives the
%% element, an empty list `undefined'; other values are kept.
-spec unwrap(term()) -> term().
unwrap([ V ]) -> V;
unwrap([]) -> undefined;
unwrap(V) -> V.

%% @doc The languages that have a text in any of the translated values.
-spec language(Values) -> [ atom() ]
    when
        Values :: [ #trans{} | term() ].
language(Values) ->
    lists:usort([ Lang || #trans{ tr = Tr } <- Values, {Lang, _} <- Tr ]).

%% @doc Convert a Bolt datetime in the given timezone to UTC.
-spec datetime(DateTime, Timezone) -> calendar:datetime() | undefined
    when
        DateTime :: calendar:datetime() | undefined,
        Timezone :: binary().
datetime(undefined, _Tz) ->
    undefined;
datetime(DateTime, Tz) ->
    z_datetime:to_utc(DateTime, Tz).


%% Internal

first_value(Values) ->
    case lists:sort(maps:to_list(Values)) of
        [ {_, V} | _ ] -> V;
        [] -> undefined
    end.

type_paths(Type, Slug, #{ singular_slugs := Singular }) ->
    Types = lists:usort([ Type, maps:get(Type, Singular, Type) ]),
    case is_path_segment(Slug) andalso lists:all(fun is_path_segment/1, Types) of
        true when Slug =:= <<>> -> [ <<"/", T/binary>> || T <- Types ];
        true -> [ <<"/", T/binary, "/", Slug/binary>> || T <- Types ];
        false -> []
    end.

%% Unreserved URL characters only (not `.' or `..'), so the path needs no
%% encoding and is one line of `alternative_uris'.
is_path_segment(<<".">>) -> false;
is_path_segment(<<"..">>) -> false;
is_path_segment(S) ->
    re:run(S, <<"^[A-Za-z0-9._~-]*\\z">>) =/= nomatch.

%% @doc A path in Bolt's `files' folder with its segments URL-encoded.
-spec encode_path(Filename) -> binary()
    when
        Filename :: binary().
encode_path(Filename) ->
    iolist_to_binary(lists:join($/, [
        z_url:url_path_encode(Segment) || Segment <- binary:split(Filename, <<"/">>, [ global ])
    ])).

%% A relative path of plain segments, ending in `.pdf'.
is_document_path(Filename) ->
    re:run(Filename, <<"^[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*\\.pdf\\z">>, [ caseless ]) =/= nomatch
        andalso binary:match(Filename, <<"..">>) =:= nomatch.

%% A relative path of plain segments, ending in an image extension.
is_image_path(Filename) ->
    re:run(Filename, <<"^[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*\\.(jpe?g|png|webp|gif)\\z">>, [ caseless ]) =/= nomatch
        andalso binary:match(Filename, <<"..">>) =:= nomatch.

first_field(Names, Fields) ->
    first_defined([ maps:get(N, Fields, undefined) || N <- Names ]).

first_defined([]) -> undefined;
first_defined([ undefined | Rest ]) -> first_defined(Rest);
first_defined([ V | _ ]) -> V.

%% Published and timed items are published, `held' and `draft' are not.
is_published(<<"published">>) -> true;
is_published(<<"timed">>) -> true;
is_published(_) -> false.

%% Bolt locales such as `nl' or `nl_NL' to the Zotonic language atom of the
%% main language (`nl'), as sites enable main languages. Only existing
%% language atoms are returned, unknown locales give `error'.
to_language(Locale) when is_binary(Locale) ->
    [ Main | _ ] = binary:split(Locale, [ <<"_">>, <<"-">> ]),
    case z_language:to_language_atom(Main) of
        {ok, Lang} -> {ok, Lang};
        {error, _} -> error
    end;
to_language(_) ->
    error.
