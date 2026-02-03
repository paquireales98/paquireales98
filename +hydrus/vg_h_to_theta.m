function theta = vg_h_to_theta(h, theta_r, theta_s, alpha, n)
% VG_H_TO_THETA: Convierte presión (h) a contenido volumétrico (theta)
% usando la ecuación de van Genuchten
%
% SINTAXIS:
%   theta = vg_h_to_theta(h, theta_r, theta_s, alpha, n)
%
% ENTRADAS:
%   h       - Presión/carga [cm] (valores NEGATIVOS para succión)
%   theta_r - Contenido de agua residual [-]
%   theta_s - Contenido de agua a saturación [-]
%   alpha   - Parámetro alfa de van Genuchten [1/cm]
%   n       - Parámetro n de van Genuchten [-]
%
% SALIDA:
%   theta   - Contenido volumétrico de agua [-]
%
% ECUACIÓN:
%   Se = [1 + (alpha*|h|)^n]^(-m)
%   theta = theta_r + (theta_s - theta_r) * Se
%   donde m = 1 - 1/n
%
% EJEMPLO:
%   C = config('sevilla', 'lechuga', 5, 'manual');
%   h = -1000;  % Presión de 1000 cm de succión
%   theta = vg_h_to_theta(h, C.soil.theta_r, C.soil.theta_s, ...
%                         C.soil.alpha, C.soil.n)
%
% NOTAS:
%   - Para h >= 0 (saturación), devuelve theta_s
%   - Para h muy negativo, converge a theta_r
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

% Inicializar theta con el tamaño de h
theta = zeros(size(h));

% Para h >= 0 (saturación o encharcamiento)
saturated = h >= 0;
theta(saturated) = theta_s;

% Para h < 0 (succión)
unsaturated = h < 0;
if any(unsaturated)
    h_neg = abs(h(unsaturated));  % Trabajar con valores positivos
    
    % Calcular saturación efectiva (Se)
    Se = (1 + (alpha * h_neg).^n).^(-m);
    
    % Convertir a contenido volumétrico
    theta(unsaturated) = theta_r + (theta_s - theta_r) * Se;
end

end