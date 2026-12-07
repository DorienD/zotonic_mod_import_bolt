{# Bolt import panel on Admin › Imports (mod_import_bolt). #}
{% if m.acl.use.mod_import_bolt %}
{% compose "_admin_maintenance_panel.tpl" title=_"Bolt import" panel_id="import-bolt" %}
{% block tools %}
    <p>{_ Import the content of a Bolt CMS 3, 4 or 5 site from its database dump (.sql). Running the import again updates what changed in Bolt and keeps the changes made in Zotonic. _}</p>

    {% wire id=#bolt type="submit" postback={bolt_upload} delegate=`mod_import_bolt` %}
    <form id="{{ #bolt }}" method="POST" action="postback" class="form">
        <div class="form-group">
            <label class="control-label" for="{{ #bolt }}-file">{_ Database dump _}</label>
            <input class="form-control" type="file" id="{{ #bolt }}-file" name="upload_file" accept=".sql,application/sql,text/plain" required>
        </div>
        <div class="checkbox">
            <label>
                <input type="checkbox" name="reimport_deleted" value="1">
                {_ Import items again that were deleted _}
            </label>
        </div>
        <button class="btn btn-primary" type="submit">{_ Start import _}</button>
        <p class="help-block">{_ The import runs in the background; this can take several minutes when images are downloaded. The import log below shows when it is done. _}</p>
    </form>

    {% live template="_admin_import_bolt_log.tpl" topic="bridge/origin/model/import_bolt/event/import_log" %}
{% endblock %}
{% endcompose %}
{% endif %}
