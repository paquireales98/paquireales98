function [theta_fc, theta_wp] = theta_fc_wp_from_config(C)
% THETA_FC_WP_FROM_CONFIG  Lee C.fao.* y calcula θ_FC y θ_WP.
% Espera en C.fao:
%   h_theta_fc_value, h_theta_fc_unit
%   h_theta_wp_value, h_theta_wp_unit

    req = ["h_theta_fc_value","h_theta_fc_unit","h_theta_wp_value","h_theta_wp_unit"];
    has = isfield(C.fao, req);
    if ~all(has)
        error('Faltan campos en C.fao: %s', strjoin(req(~has), ', '));
    end

    [theta_fc, theta_wp] = fao.theta_fc_wp_from_vg( ...
        C.soil, ...
        C.fao.h_theta_fc_value, C.fao.h_theta_fc_unit, ...
        C.fao.h_theta_wp_value, C.fao.h_theta_wp_unit);
end