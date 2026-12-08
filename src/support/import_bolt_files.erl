%% @author Dorien
%% @copyright 2026 Dorien
%% @doc Files linked from the texts of a Bolt site.
%%
%% Bolt's editor links files in its `files' folder from the HTML of a text:
%% `<a href="/files/2024-03/flyer.pdf?9acab294ab">' or `<img src=...>', also
%% as an absolute URL on the old site. On the new site these paths do not
%% exist. `links/2' finds those links in the HTML properties of an item
%% (`body*' and `*_html', also inside lists of maps), returns a media item for
%% each file and points the link to it: `/media/inline/id/<name>'. Zotonic
%% serves the file of a resource by its name there, so the link is known
%% before the file is imported and stays the same on every import.
%%
%% Media are named `bolt_file_<hash>' after the file's URL-encoded path in
%% `files', so a file linked from several texts is imported once. A file
%% that cannot be downloaded still gets its resource: upload the file there
%% and the links work.
%%
%% Only paths of plain segments with a known extension are taken; other
%% links stay as they are. Absolute links count when their host is one of
%% the option `site_hosts'.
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

-module(import_bolt_files).

-export([
    links/2,
    file_path/2,
    media_name/1,
    is_allowed_mime/1
]).

-include_lib("zotonic_core/include/zotonic.hrl").

%% Extensions of linked files, and their category.
-define(EXTENSIONS, #{
    <<"pdf">> => document, <<"doc">> => document, <<"docx">> => document,
    <<"xls">> => document, <<"xlsx">> => document, <<"ppt">> => document,
    <<"pptx">> => document, <<"odt">> => document, <<"ods">> => document,
    <<"odp">> => document,
    <<"mp3">> => audio, <<"m4a">> => audio, <<"wav">> => audio, <<"ogg">> => audio,
    <<"mp4">> => video, <<"m4v">> => video, <<"webm">> => video,
    <<"jpg">> => image, <<"jpeg">> => image, <<"png">> => image,
    <<"gif">> => image, <<"webp">> => image
}).

%% @doc Point the links to Bolt's `files' folder in the HTML properties to
%% media, and return those media. Nothing changes without `files_url'.
-spec links(Props, Options) -> {Props, [ import_bolt_map:media_spec() ]}
    when
        Props :: map(),
        Options :: import_bolt_map:options().
links(Props, #{ files_url := undefined }) ->
    {Props, []};
links(Props, Options) ->
    {Props1, Media} = walk(Props, false, Options, #{}),
    {Props1, [ M || {_, M} <- lists:sort(maps:to_list(Media)) ]}.

walk(Map, _IsHtml, Options, Acc) when is_map(Map) ->
    maps:fold(
        fun(K, V, {M, A}) ->
            {V1, A1} = walk(V, is_html_key(K), Options, A),
            {M#{ K => V1 }, A1}
        end,
        {#{}, Acc},
        Map);
walk(List, IsHtml, Options, Acc) when is_list(List) ->
    lists:mapfoldl(fun(V, A) -> walk(V, IsHtml, Options, A) end, Acc, List);
walk(#trans{ tr = Tr }, true, Options, Acc) ->
    {Tr1, Acc1} = lists:mapfoldl(
        fun({Lang, V}, A) ->
            {V1, A1} = walk(V, true, Options, A),
            {{Lang, V1}, A1}
        end,
        Acc,
        Tr),
    {#trans{ tr = Tr1 }, Acc1};
walk(Html, true, Options, Acc) when is_binary(Html) ->
    rewrite(Html, Options, Acc);
walk(V, _IsHtml, _Options, Acc) ->
    {V, Acc}.

%% Zotonic sanitizes these properties as HTML.
is_html_key(<<"body", _/binary>>) -> true;
is_html_key(K) when is_binary(K) -> binary:longest_common_suffix([ K, <<"_html">> ]) =:= 5;
is_html_key(_) -> false.

rewrite(Html, Options, Acc) ->
    case re:run(Html, <<"\\b(?:href|src)\\s*=\\s*\"([^\"]*)\"">>, [ global, caseless, {capture, [1], index} ]) of
        nomatch ->
            {Html, Acc};
        {match, Matches} ->
            {Parts, Rest, Acc1} = lists:foldl(
                fun([{Start, Len}], {Ps, Pos, A}) ->
                    Url = binary:part(Html, Start, Len),
                    Before = binary:part(Html, Pos, Start - Pos),
                    case file_path(Url, Options) of
                        {ok, Path, Category} ->
                            Name = media_name(Path),
                            Medium = #{
                                name => Name,
                                category => Category,
                                source => {file, <<(maps:get(files_url, Options))/binary, (import_bolt_map:encode_path(Path))/binary>>},
                                props => #{ <<"title">> => filename:basename(Path) }
                            },
                            {[ <<"/media/inline/id/", Name/binary>>, Before | Ps ], Start + Len, A#{ Name => Medium }};
                        error ->
                            {[ Url, Before | Ps ], Start + Len, A}
                    end
                end,
                {[], 0, Acc},
                Matches),
            Tail = binary:part(Html, Rest, byte_size(Html) - Rest),
            {iolist_to_binary(lists:reverse([ Tail | Parts ])), Acc1}
    end.

%% @doc The path in Bolt's `files' folder (decoded) and the media category of
%% a link, or `error' when it is not a link to a file there.
-spec file_path(Url, Options) -> {ok, Path, Category} | error
    when
        Url :: binary(),
        Options :: map(),
        Path :: binary(),
        Category :: atom().
file_path(Url, Options) ->
    [ NoFragment | _ ] = binary:split(z_string:trim(Url), <<"#">>),
    [ NoQuery | _ ] = binary:split(NoFragment, <<"?">>),
    case files_path(NoQuery, maps:get(site_hosts, Options, [])) of
        {ok, Encoded} ->
            case uri_string:percent_decode(Encoded) of
                Path when is_binary(Path) -> check_path(Path);
                _ -> error
            end;
        error ->
            error
    end.

files_path(<<"/files/", Path/binary>>, _Hosts) ->
    {ok, Path};
files_path(<<"http", _/binary>> = Url, Hosts) ->
    case uri_string:parse(Url) of
        #{ scheme := Scheme, host := Host, path := <<"/files/", Path/binary>> }
            when Scheme =:= <<"https">>; Scheme =:= <<"http">> ->
            case lists:member(z_string:to_lower(Host), [ z_string:to_lower(H) || H <- Hosts ]) of
                true -> {ok, Path};
                false -> error
            end;
        _ ->
            error
    end;
files_path(_Url, _Hosts) ->
    error.

%% A relative path of segments without `.', `..', backslashes or control
%% characters, with a known extension.
check_path(Path) ->
    Segments = binary:split(Path, <<"/">>, [ global ]),
    IsPlain = lists:all(
        fun(S) ->
            S =/= <<>> andalso S =/= <<".">> andalso S =/= <<"..">>
                andalso re:run(S, <<"[\\x00-\\x1f\\x7f\\\\]">>) =:= nomatch
        end,
        Segments),
    Ext = z_string:to_lower(filename:extension(Path)),
    case IsPlain andalso maps:find(drop_dot(Ext), ?EXTENSIONS) of
        {ok, Category} -> {ok, Path, Category};
        _ -> error
    end.

drop_dot(<<".", Ext/binary>>) -> Ext;
drop_dot(Ext) -> Ext.

%% @doc The name of the media resource of a file in Bolt's `files' folder:
%% `bolt_file_<hash>' of its URL-encoded path.
-spec media_name(Path) -> binary()
    when
        Path :: binary().
media_name(Path) ->
    <<"bolt_file_", (integer_to_binary(erlang:phash2(import_bolt_map:encode_path(Path))))/binary>>.

%% @doc True for the kinds of files a linked file may be: images (no SVG),
%% audio, video, PDF and office documents.
-spec is_allowed_mime(Mime) -> boolean()
    when
        Mime :: binary() | undefined.
is_allowed_mime(<<"image/svg", _/binary>>) -> false;
is_allowed_mime(<<"image/", _/binary>>) -> true;
is_allowed_mime(<<"audio/", _/binary>>) -> true;
is_allowed_mime(<<"video/", _/binary>>) -> true;
is_allowed_mime(<<"application/pdf">>) -> true;
is_allowed_mime(<<"application/msword">>) -> true;
is_allowed_mime(<<"application/vnd.ms-", _/binary>>) -> true;
is_allowed_mime(<<"application/vnd.openxmlformats-officedocument.", _/binary>>) -> true;
is_allowed_mime(<<"application/vnd.oasis.opendocument.", _/binary>>) -> true;
is_allowed_mime(_) -> false.
