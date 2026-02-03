function u = step_histeresis(Dr, cfg)
% Devuelve lámina horaria (mm/h)
TAW = 1000*(cfg.soil.theta_s - cfg.soil.theta_r)*cfg.cultivo.Zr_max; %# simplificado
RAW = cfg.cultivo.p_tab*TAW;

if Dr > RAW + cfg.controlador.lim_sup
    u = 10;     % mm/h (ejemplo)
elseif Dr < RAW + cfg.controlador.lim_inf
    u = 0;
else
    u = 0;
end
end