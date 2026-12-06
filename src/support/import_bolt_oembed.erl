%% @author Dorien
%% @copyright 2026 Dorien
%% @doc Page metadata of a YouTube or Vimeo video from the service's oEmbed
%% API, for the media import.
%%
%% Zotonic's media import fetches the video page first. YouTube rate limits
%% repeated fetches (429) and Vimeo's bot protection refuses them (403); the
%% import then fails before `mod_video_embed' sees the URL. The oEmbed APIs
%% are not blocked. `metadata/2' returns their answer as the page metadata
%% `mod_video_embed' reads: the player size (`og:video:width',
%% `og:video:height'), the title and the thumbnail.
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

-module(import_bolt_oembed).

-export([
    metadata/2,
    oembed_url/1,
    to_metadata/2
]).

-include_lib("zotonic_stdlib/include/z_url_metadata.hrl").

%% Tries of the oEmbed API, and the pause between them (ms).
-define(TRIES, 4).
-define(RETRY_PAUSE, 10000).

%% @doc Fetch the oEmbed data of a canonical video URL (see
%% `import_bolt_map:video_url/1') and return it as page metadata.
-spec metadata(Url, Context) -> {ok, z_url_metadata:metadata()} | {error, term()}
    when
        Url :: binary(),
        Context :: z:context().
metadata(Url, Context) ->
    case oembed_url(Url) of
        undefined ->
            {error, unsupported};
        OEmbedUrl ->
            case fetch(OEmbedUrl, ?TRIES, Context) of
                {ok, #{} = JSON} -> to_metadata(Url, JSON);
                {ok, _} -> {error, oembed};
                {error, _} = Error -> Error
            end
    end.

%% Vimeo's oEmbed API (behind Cloudflare) answers now and then with a 500
%% when it is called often; try again after a pause.
fetch(OEmbedUrl, Tries, Context) ->
    case z_fetch:fetch_json(OEmbedUrl, [], Context) of
        {error, {Code, _, _, _, _}} when Tries > 1, (Code >= 500 orelse Code =:= 429) ->
            timer:sleep(?RETRY_PAUSE),
            fetch(OEmbedUrl, Tries - 1, Context);
        Result ->
            Result
    end.

%% @doc The oEmbed API URL for a YouTube or Vimeo video URL.
-spec oembed_url(Url) -> binary() | undefined
    when
        Url :: binary().
oembed_url(<<"https://www.youtube.com/", _/binary>> = Url) ->
    <<"https://www.youtube.com/oembed?format=json&url=", (z_url:url_encode(Url))/binary>>;
oembed_url(<<"https://vimeo.com/", _/binary>> = Url) ->
    <<"https://vimeo.com/api/oembed.json?url=", (z_url:url_encode(Url))/binary>>;
oembed_url(_Url) ->
    undefined.

%% @doc Page metadata from an oEmbed answer; an error without player size.
-spec to_metadata(Url, OEmbed) -> {ok, z_url_metadata:metadata()} | {error, oembed}
    when
        Url :: binary(),
        OEmbed :: map().
to_metadata(Url, #{ <<"width">> := W, <<"height">> := H } = OEmbed)
    when is_integer(W), is_integer(H) ->
    Props = [
        {<<"og:video:width">>, integer_to_binary(W)},
        {<<"og:video:height">>, integer_to_binary(H)},
        {<<"og:title">>, maps:get(<<"title">>, OEmbed, undefined)},
        {<<"og:image">>, maps:get(<<"thumbnail_url">>, OEmbed, undefined)}
    ],
    {ok, #url_metadata{
        final_url = Url,
        content_type = <<"text/html">>,
        content_type_options = [],
        content_length = 0,
        metadata = [ {K, V} || {K, V} <- Props, is_binary(V) ],
        headers = [],
        links = #{},
        partial_data = <<>>
    }};
to_metadata(_Url, _OEmbed) ->
    {error, oembed}.
