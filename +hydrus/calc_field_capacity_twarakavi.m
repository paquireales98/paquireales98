function [theta_fc, h_fc] = calc_field_capacity_twarakavi(theta_r, theta_s, alpha, n, Ks)
% CALC_FIELD_CAPACITY_TWARAKAVI  Método de Twarakavi et al. (2009)
%
% Referencia: Twarakavi et al. (2009), implementado en HYDRUS-1D
%
% Entradas:
%   theta_r : contenido de agua residual [cm³/cm³]
%   theta_s : contenido de agua saturado [cm³/cm³]
%   alpha   : parámetro α de van Genuchten [1/cm]
%   n       : parámetro n de van Genuchten [-]
%   Ks      : conductividad hidráulica saturada [cm/día]
%
% Salidas:
%   theta_fc : contenido de agua a capacidad de campo [cm³/cm³]
%   h_fc     : altura de presión correspondiente [cm]

% Saturación efectiva según Twarakavi et al. (2009)
% Nota: θ_FC corresponde a K ≈ 0.01 cm/día
S_fc = n^(-0.60 * (2 + log10(Ks)));

% Contenido volumétrico a capacidad de campo
theta_fc = theta_r + (theta_s - theta_r) * S_fc;

% Calcular h_fc correspondiente (inversa de van Genuchten)
if nargout > 1
    m = 1 - 1/n;
    h_fc = -1/alpha * (S_fc^(-1/m) - 1)^(1/n);
end

end