function [theta_fc, theta_wp] = theta_fc_wp_from_vg(soil, h_fc_val, h_fc_unit, h_wp_val, h_wp_unit)
% THETA_FC_WP_FROM_VG  θ_FC y θ_WP con van Genuchten para heads configurables.
%   soil       : struct {theta_r, theta_s, alpha (1/cm), n}
%   h_fc_val   : valor de succión para FC (p.ej. 33 o 300)
%   h_fc_unit  : "kPa" o "cm" (por defecto "kPa" si se omite)
%   h_wp_val   : valor de succión para WP (p.ej. 1500 o 15000)
%   h_wp_unit  : "kPa" o "cm" (por defecto "kPa" si se omite)

    if nargin < 3 || isempty(h_fc_unit), h_fc_unit = "kPa"; end
    if nargin < 5 || isempty(h_wp_unit), h_wp_unit = "kPa"; end

    theta_fc = fao.vg_theta_at(h_fc_val, h_fc_unit, soil);
    theta_wp = fao.vg_theta_at(h_wp_val, h_wp_unit, soil);
end