function out = evap_layer_params(theta_fc, theta_wp, Ze_m, method)
% EVAP_LAYER_PARAMS  AFE (REW) y AET (TEW) a partir de θFC y θWP.
% - TEW SIEMPRE por fórmula FAO-56: TEW = 1000*(θFC - 0.5*θWP)*Ze.  (Cap. 7) 
% - REW por mezcla ponderada de las "cajas" (rangos) de la Tabla 19.

if nargin<4 || isempty(method), method = "table"; end

% --- Chequeos ---
theta_fc = double(theta_fc);  theta_wp = double(theta_wp);  Ze_m = double(Ze_m);
assert(isscalar(theta_fc) && isscalar(theta_wp) && isscalar(Ze_m), ...
    'theta_fc, theta_wp y Ze_m deben ser escalares.');

% --- Tabla ---
T = fao.table19_notes();

% Forzar todo a columna
fc_min  = T.theta_fc_min(:);   fc_max  = T.theta_fc_max(:);
wp_min  = T.theta_wp_min(:);   wp_max  = T.theta_wp_max(:);
rew_min = T.rew_min(:);        rew_max = T.rew_max(:);      rew_mid = T.rew_mid(:);
t0_mid  = T.tew0p10_mid(:);    t0_min  = T.tew0p10_min(:);  t0_max  = T.tew0p10_max(:);

n = numel(fc_min);
assert(all([numel(fc_max),numel(wp_min),numel(wp_max), ...
            numel(rew_min),numel(rew_max),numel(rew_mid), ...
            numel(t0_mid),numel(t0_min),numel(t0_max)] == n), ...
       'table19_notes: longitudes inconsistentes.');

% === Distancia punto -> caja (0 si cae dentro) ===
dx = max([fc_min - theta_fc, zeros(n,1), theta_fc - fc_max], [], 2);
dy = max([wp_min - theta_wp, zeros(n,1), theta_wp - wp_max], [], 2);
d  = hypot(dx, dy);

% === Pesos (1/dist). Si todos d>0, mezcla suave; si entra en una caja, peso→∞ para esa caja.
w = 1 ./ max(d, 1e-9);
if ~isfinite(sum(w)) || sum(w)==0, w = ones(n,1)/n; else, w = w / sum(w); end

% REW por mezcla y acotado al rango mezclado
rew_mid_w = sum(w .* rew_mid);
rew_min_w = sum(w .* rew_min);
rew_max_w = sum(w .* rew_max);
REW_mm    = min(max(rew_mid_w, rew_min_w), rew_max_w);

% (Opcional) rango TEW de tabla (referido a Ze=0.10 m)
tew0_mid_w = sum(w .* t0_mid);
tew0_min_w = sum(w .* t0_min);
tew0_max_w = sum(w .* t0_max);

% === TEW por fórmula FAO-56 ===
TEW_mm = 1000 * (theta_fc - 0.5*theta_wp) * Ze_m;   % θ en m3/m3, Ze en m
TEW_mm = max(TEW_mm, 0);                            % seguridad
REW_mm = min(REW_mm, TEW_mm + 1e-6);                % físico: REW ≤ TEW

% Salida
out = struct();
out.REW_mm = REW_mm;
out.TEW_mm = TEW_mm;
out.bounds = struct('REW_mm',     [rew_min_w, rew_max_w], ...
                    'TEW0p10_mm', [tew0_min_w, tew0_max_w], ...
                    'Ze_ref_m',   0.10, ...
                    'TEW0p10_mid', tew0_mid_w);
out.meta   = struct('method', string(method), ...
                    'note',   'REW mezcla de cajas; TEW fórmula FAO-56');
end