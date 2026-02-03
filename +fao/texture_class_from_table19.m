function [tex, idx] = texture_class_from_table19(theta_fc, theta_wp)
% Devuelve 'coarse' | 'medium' | 'fine' según la fila más cercana de Tabla 19.
T = fao.table19_notes();
d = hypot(theta_fc - T.theta_fc_mid, theta_wp - T.theta_wp_mid);
[~, idx] = min(d);

coarse_names = ["Arenoso","Arenoso Franco","Franco Arenoso"];
fine_names   = ["Franco Arcillo Limoso","Arcillo Limoso","Arcilloso"];

name = T.names(idx);
if any(name == coarse_names)
    tex = "coarse";
elseif any(name == fine_names)
    tex = "fine";
else
    tex = "medium";
end
end