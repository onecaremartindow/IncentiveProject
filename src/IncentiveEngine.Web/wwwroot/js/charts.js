// Thin Chart.js interop for the analytical dashboard.
// .NET calls window.incentiveCharts.render(canvasId, config) with a Chart.js config object.
window.incentiveCharts = {
    _instances: {},

    render: function (id, config) {
        try {
            var el = document.getElementById(id);
            if (!el || typeof Chart === "undefined") return false;

            // Recreate cleanly on every render (data refresh / theme change).
            if (this._instances[id]) {
                this._instances[id].destroy();
                delete this._instances[id];
            }

            config.options = config.options || {};
            config.options.responsive = true;
            config.options.maintainAspectRatio = false;

            this._instances[id] = new Chart(el.getContext("2d"), config);
            return true;
        } catch (e) {
            console.error("chart render failed for " + id, e);
            return false;
        }
    },

    dispose: function (id) {
        if (this._instances[id]) {
            this._instances[id].destroy();
            delete this._instances[id];
        }
    }
};
