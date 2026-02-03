function theta_fc = calc_field_capacity_vg(theta_r, theta_s, alpha, n, h_fc)
% CALC_FIELD_CAPACITY_VG  Calcula θ_FC usando van Genuchten
%
% Entradas:
%   theta_r : contenido de agua residual [cm³/cm³]
%   theta_s : contenido de agua saturado [cm³/cm³]
%   alpha   : parámetro de van Genuchten [1/cm]
%   n       : parámetro de van Genuchten [-]
%   h_fc    : altura de presión para FC [cm] (por defecto -330 cm)
%
% Salida:
%   theta_fc : contenido de agua a capacidad de campo [cm³/cm³]

if nargin < 5 || isempty(h_fc)
    h_fc = -330;  % Valor estándar (pF 2.5)
end

% Parámetro m de van Genuchten
m = 1 - 1/n;

% Saturación efectiva (ecuación de van Genuchten)
Se = (1 + (alpha * abs(h_fc))^n)^(-m);

% Contenido volumétrico a capacidad de campo
theta_fc = theta_r + (theta_s - theta_r) * Se;

end