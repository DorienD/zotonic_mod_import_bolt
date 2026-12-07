{# Log of the last Bolt imports, updated live from _admin_import_tools.tpl. #}
{% with m.import_bolt.import_log as runs %}
{% if runs %}
    <h4>{_ Import log _}</h4>
    <table class="table table-condensed">
        <thead>
            <tr>
                <th>{_ Started _}</th>
                <th>{_ Finished _}</th>
                <th>{_ Status _}</th>
                <th>{_ File _}</th>
            </tr>
        </thead>
        <tbody>
            {% for run in runs %}
                <tr>
                    <td>{{ run.started|date:"Y-m-d H:i:s" }}</td>
                    <td>{% if run.finished %}{{ run.finished|date:"Y-m-d H:i:s" }}{% else %}&ndash;{% endif %}</td>
                    <td>
                        {% if run.status == `running` %}
                            <span class="label label-info">{_ Running _}</span>
                        {% elif run.status == `done` %}
                            <span class="label label-success">{_ Done _}</span>
                        {% elif run.status == `error` %}
                            <span class="label label-danger">{_ Failed _}</span>
                        {% else %}
                            <span class="label label-warning">{_ Interrupted _}</span>
                        {% endif %}
                    </td>
                    <td>
                        {{ run.filename|escape }}
                        {% if run.user_id %}<br><span class="text-muted">{{ run.user_id.title }}</span>{% endif %}
                    </td>
                </tr>
                {% if run.text %}
                    <tr>
                        <td colspan="4" class="text-muted small" style="border-top: 0">{{ run.text|escape }}</td>
                    </tr>
                {% endif %}
            {% endfor %}
        </tbody>
    </table>
{% endif %}
{% endwith %}
