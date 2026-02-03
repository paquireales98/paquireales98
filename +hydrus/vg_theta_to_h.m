function h = vg_theta_to_h(theta, theta_r, theta_s, alpha, n)
% VG_THETA_TO_H: Convierte contenido volumétrico (theta) a presión (h)
% usando la INVERSIÓN de la ecuación de van Genuchten
%
% SINTAXIS:
%   h = vg_theta_to_h(theta, theta_r, theta_s, alpha, n)
%
% ENTRADAS:
%   theta   - Contenido volumétrico de agua [-]
%   theta_r - Contenido de agua residual [-]
%   theta_s - Contenido de agua a saturación [-]
%   alpha   - Parámetro alfa de van Genuchten [1/cm]
%   n       - Parámetro n de van Genuchten [-]
%
% SALIDA:
%   h       - Presión/carga [cm] (valores NEGATIVOS para succión)
%
% ECUACIÓN INVERSA:
%   Se = (theta - theta_r) / (theta_s - theta_r)
%   h = -1/alpha * [(Se^(-1/m) - 1)^(1/n)]
%   donde m = 1 - 1/n
%
% EJEMPLO:
%   C = config('sevilla', 'lechuga', 5, 'manual');
%   theta = 0.25;  % Contenido volumétrico
%   h = vg_theta_to_h(theta, C.soil.theta_r, C.soil.theta_s, ...
%                     C.soil.alpha, C.soil.n)
%
% NOTAS:
%   - Para theta >= theta_s, devuelve h = 0 (saturación)
%   - Para theta <= theta_r, devuelve h muy negativo (-1e6 cm)
%   - Esta es la función CRÍTICA para preparar condiciones iniciales de HYDRUS
%
% Autor: Erid
% Fecha: 2025

% Validación de entradas
if any(theta_r < 0) || any(theta_s < 0) || any(theta_r >= theta_s)
    error('Parámetros inválidos: 0 ≤ theta_r < theta_s ≤ 1');
end
if alpha <= 0 || n <= 1
    error('Parámetros inválidos: alpha > 0, n > 1');
end

% Calcular m según relación de Mualem
m = 1 - 1/n;

% Inicializar h con el tamaño de theta
h = zeros(size(theta));

% Caso 1: theta >= theta_s (saturación)
saturated = theta >= theta_s;
h(saturated) = 0;

% Caso 2: theta <= theta_r (extremadamente seco)
too_dry = theta <= theta_r;
h(too_dry) = -1e6;  % Valor muy negativo (extremadamente seco)

% Caso 3: theta_r < theta < theta_s (rango válido)
valid = ~saturated & ~too_dry;

if any(valid)
    % Calcular saturación efectiva (Se)
    Se = (theta(valid) - theta_r) ./ (theta_s - theta_r);
    
    % Limitar Se para evitar problemas numéricos
    Se = max(Se, 1e-10);  % Evitar Se = 0
    Se = min(Se, 1-1e-10); % Evitar Se = 1
    
    % Invertir ecuación de van Genuchten
    % Se = [1 + (alpha*|h|)^n]^(-m)
    % Se^(-1/m) = 1 + (alpha*|h|)^n
    % (alpha*|h|)^n = Se^(-1/m) - 1
    % |h| = 1/alpha * [(Se^(-1/m) - 1)^(1/n)]
    
    term1 = Se.^(-1/m) - 1;
    term1 = max(term1, 0);  % Evitar raíz de número negativo
    
    h_abs = (1/alpha) * (term1.^(1/n));
    
    % h es negativo (succión)
    h(valid) = -h_abs;
end

% Advertir si hay valores fuera de rango
if any(theta > theta_s + 0.01)
    warning('Hay valores de theta > theta_s (%.3f). Se forzaron a h = 0', theta_s);
end
if any(theta < theta_r - 0.01)
    warning('Hay valores de theta < theta_r (%.3f). Se forzaron a h muy negativo', theta_r);
end

end