function theta = vg_theta_at(h_value, unit, soil)
% VG_THETA_AT  Contenido volumétrico θ(h) con van Genuchten-Mualem.
%   h_value : succión (positiva) en kPa o cm de H2O (según 'unit')
%   unit    : "kPa" (por defecto) o "cm"  [insensible a may/min]
%   soil    : struct {theta_r, theta_s, alpha (1/cm), n}
%   theta   : contenido volumétrico (m3/m3)
%
% Referencias:
% - Conversión: 1 kPa ≈ 10.19716 cm H2O.  (cmH2O <-> kPa) 
% - HYDRUS/van Genuchten: α en 1/cm; h en cm.
% 
% Nota de signo: usamos |h| (succión matricial). Si trabajas con h<0 (tensión),
% pasa h_value ya en magnitud y especifica la unidad correcta.

    if nargin < 2 || isempty(unit), unit = "kPa"; end
    u = lower(string(unit));

    switch u
        case {"kpa"}
            h_cm = abs(h_value) * 10.19716;   % kPa -> cm H2O
        case {"cm","cmh2o","cm_h2o"}
            h_cm = abs(h_value);              % ya en cm
        otherwise
            error('vg_theta_at: unidad no reconocida. Usa "kPa" o "cm".');
    end

    % --- van Genuchten ---
    alpha = soil.alpha;    % 1/cm
    n     = soil.n;
    if n <= 1
        error('vg_theta_at: se requiere n>1 para m=1-1/n.');
    end
    m     = 1 - 1/n;

    Se    = 1 ./ (1 + (alpha .* h_cm).^n) .^ m;        % saturación efectiva
    theta = soil.theta_r + Se .* (soil.theta_s - soil.theta_r);
end