function init_case(cfg, run_id)
% INIT_CASE  Crea una carpeta de corrida, copia la plantilla HYDRUS
%            y escribe un SELECTOR.IN coherente con 'cfg'.

root_dir = cfg.paths.root_dir;
tpl_dir  = fullfile(root_dir, "ref_templates", "h1d_base_atm_root");
run_dir  = fullfile(root_dir, "runs", run_id);

if ~exist(run_dir, "dir"); mkdir(run_dir); end
copyfile(tpl_dir, run_dir);     % Copia todo el proyecto base (atmósfera, malla, etc.)

% Genera SELECTOR.IN a partir de tu cfg (unidades, dt, suelo, etc.)
hydrus.write_SELECTOR_IN(cfg, run_dir);

fprintf('Caso inicializado en: %s\n', run_dir);
end