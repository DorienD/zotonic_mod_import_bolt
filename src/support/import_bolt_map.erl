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

    field/2,
    text/2,
    html_text/2,
    html/2,
    value/2,
    url/2,
    clean_html/1,
    unwrap/1,
    language/1,
    datetime/2
]).

-export_type([
    options/0
]).

-include_lib("zotonic_core/include/zotonic.hrl").

-type options() :: #{
    timezone := binary(),
    default_locale := binary(),
    categories := #{ binary() => binary() | atom() },
    reimport_deleted := boolean(),
    prefix => binary()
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
            reimport_deleted => false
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
        <<"is_protected">> => false
    },
    maps:filter(fun(_K, V) -> V =/= undefined andalso V =/= [] end, Props).

%% @doc Default edges of a content item: `subject' to its taxonomy terms and
%% `relation' to related items. `Names' maps Bolt content ids and taxonomy
%% ids (as `{taxonomy, Id}') to resource names; unknown ones are left out.
-spec edges(Content, Names, Options) -> [ {binary(), binary()} ]
    when
        Content :: import_bolt_content:content(),
        Names :: #{ integer() | {taxonomy, integer()} => binary() },
        Options :: options().
edges(#{ taxonomies := Taxonomies, relations := Relations }, Names, _Options) ->
    Subjects = [ {<<"subject">>, N} || #{ id := TId } <- Taxonomies, {ok, N} <- [ maps:find({taxonomy, TId}, Names) ] ],
    Related = [ {<<"relation">>, N} || To <- Relations, {ok, N} <- [ maps:find(To, Names) ] ],
    lists:usort(Subjects) ++ Related.


%% Helpers for site mappings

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
plain_text(#{ type := Type }, V) when is_binary(V), (Type =:= <<"text">> orelse Type =:= <<"textarea">>) ->
    z_html:unescape(V);
plain_text(_Field, V) ->
    V.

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
