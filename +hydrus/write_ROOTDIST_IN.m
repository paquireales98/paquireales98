function write_ROOTDIST_IN(root_data, output_dir)
% WRITE_ROOTDIST_IN: Escribe distribución de raíces
%
% Entrada:
%   root_data - Struct con:
%       .z_nodes - Profundidades [cm]
%       .b_z     - Densidad de raíces normalizada [-]
%       .Zr      - Profundidad máxima de raíces [cm]

filepath = fullfile(output_dir, 'ROOTDIST.IN');
fid = fopen(filepath, 'w');
assert(fid > 0, 'No se pudo abrir %s para escritura', filepath);

NumNP = length(root_data.z_nodes);

% Cabecera
fprintf(fid, 'Pcp_File_Version=4\n');
fprintf(fid, '%d\n', NumNP);

% Escribir z y b(z)
for i = 1:NumNP
    z = root_data.z_nodes(i);
    
    % Calcular b(z) según modelo
    if abs(z) <= abs(root_data.Zr)
        % Distribución lineal decreciente (típica)
        b_z = (1 - abs(z) / abs(root_data.Zr)) / abs(root_data.Zr);
    else
        b_z = 0;  % Sin raíces más allá de Zr
    end
    
    fprintf(fid, '%8.2f %10.6f\n', z, b_z);
end

fclose(fid);
fprintf('✓ ROOTDIST.IN escrito en: %s\n', filepath);
end