function copy_template(template_dir, work_dir)
% COPY_TEMPLATE: Copia archivos de template a carpeta de trabajo
%
% Uso:
%   hydrus.copy_template(template_dir, work_dir_day_k);

if ~exist(work_dir, 'dir')
    mkdir(work_dir);
end

files_to_copy = {'SELECTOR.IN', 'PROFILE.DAT', 'ATMOSPH.IN', 'ROOTDIST.IN'};

for i = 1:length(files_to_copy)
    src = fullfile(template_dir, files_to_copy{i});
    dst = fullfile(work_dir, files_to_copy{i});
    
    if exist(src, 'file')
        copyfile(src, dst);
    else
        warning('Archivo no encontrado: %s', src);
    end
end

fprintf('✓ Template copiado a: %s\n', work_dir);
end