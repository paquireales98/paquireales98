function theta_wp = calc_wilting_point_vg(theta_r, theta_s, alpha, n, h_wp)
% CALC_WILTING_POINT_VG  Calcula θ_wp usando van Genuchten
%
% Entradas:
%   theta_r : contenido de agua residual [cm³/cm³]
%   theta_s : contenido de agua saturado [cm³/cm³]
%   alpha   : parámetro α de van Genuchten [1/cm]
%   n       : parámetro n de van Genuchten [-]
%   h_wp    : altura de presión en marchitez [cm] 
%             (por defecto -15000 cm = pF 4.2)
%             O usa el P3 de Feddes si lo tienes
%
% Salida:
%   theta_wp : contenido de agua en punto de marchitez [cm³/cm³]

if nargin < 5 || isempty(h_wp)
    h_wp = -15000;  % Valor estándar (pF 4.2, -1500 kPa)
end

% Parámetro m de van Genuchten
m = 1 - 1/n;

% Saturación efectiva (ecuación de van Genuchten)
Se = (1 + (alpha * abs(h_wp))^n)^(-m);

% Contenido volumétrico en punto de marchitez
theta_wp = theta_r + (theta_s - theta_r) * Se;

end