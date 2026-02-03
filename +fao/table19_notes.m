function T = table19_notes()
% TABLE19_NOTES  Tabla 19 (FAO-56) programática (rangos) + valores "mid".
names = [ ...
  "Arenoso"
  "Arenoso Franco"
  "Franco Arenoso"
  "Franco"
  "Franco Limoso"
  "Limoso"
  "Franco Arcillo Limoso"
  "Arcillo Limoso"
  "Arcilloso"];

theta_fc_min = [0.07 0.11 0.18 0.20 0.22 0.28 0.30 0.30 0.32]';
theta_fc_max = [0.17 0.19 0.28 0.30 0.36 0.36 0.37 0.42 0.40]';
theta_wp_min = [0.02 0.03 0.06 0.07 0.09 0.12 0.17 0.17 0.20]';
theta_wp_max = [0.07 0.10 0.16 0.17 0.21 0.22 0.24 0.29 0.24]';
dtheta_min   = [0.05 0.06 0.11 0.13 0.13 0.16 0.13 0.13 0.12]';
dtheta_max   = [0.11 0.12 0.15 0.18 0.19 0.20 0.18 0.19 0.20]';
rew_min      = [ 2   4   6   8   8   8   8   8   8]';
rew_max      = [ 7   8  10  10  11  11  11  12  12]';
tew0p10_min  = [ 6   9  15  16  18  22  22  22  22]';
tew0p10_max  = [12  14  20  22  25  26  27  28  29]';

theta_fc_mid = 0.5*(theta_fc_min + theta_fc_max);
theta_wp_mid = 0.5*(theta_wp_min + theta_wp_max);
rew_mid      = 0.5*(rew_min + rew_max);
tew0p10_mid  = 0.5*(tew0p10_min + tew0p10_max);

T = struct();
T.names         = names;
T.theta_fc_min  = theta_fc_min;  T.theta_fc_max  = theta_fc_max;
T.theta_wp_min  = theta_wp_min;  T.theta_wp_max  = theta_wp_max;
T.dtheta_min    = dtheta_min;    T.dtheta_max    = dtheta_max;
T.rew_min       = rew_min;       T.rew_max       = rew_max;
T.tew0p10_min   = tew0p10_min;   T.tew0p10_max   = tew0p10_max;
T.theta_fc_mid  = theta_fc_mid;  T.theta_wp_mid  = theta_wp_mid;
T.rew_mid       = rew_mid;       T.tew0p10_mid   = tew0p10_mid;

% (opcional) tabla para inspección
T.table = table(names, theta_fc_min, theta_fc_max, theta_wp_min, theta_wp_max, ...
                dtheta_min, dtheta_max, rew_min, rew_max, tew0p10_min, tew0p10_max);
end